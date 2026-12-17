using System.Buffers;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Channels;
using MQTTnet;
using MQTTnet.Formatter;
using MQTTnet.Protocol;

namespace SendSnow.Core;

internal interface IRelay : IDisposable
{
    event Action<bool>? Connection;
    event Func<byte[], bool>? Packet;
    event Action<string, byte[]>? PairingPacket;
    event Action<string, bool>? PairingSubscription;
    void Start(string id);
    bool Publish(string peer, byte[] data, Action<bool>? onBrokerReceipt = null);
    void SetPairingAddress(string? address);
}

// The inbox carries ciphertext. A separate, temporary exact topic carries
// the pairing knock. No packet is retained by the broker.
internal sealed class SnowRelay : IRelay
{
    private sealed record RelayCommand(MqttApplicationMessage? Message, Action<bool>? BrokerReceipt = null);

    private const string Endpoint = "wss://broker.emqx.io:8084/mqtt";
    private readonly string clientId;
    private readonly CancellationTokenSource lifetime = new();
    private volatile Channel<RelayCommand>? queue;
    private volatile string? pairingAddress;
    private volatile bool stopping;
    public event Action<bool>? Connection;
    public event Func<byte[], bool>? Packet;
    public event Action<string, byte[]>? PairingPacket;
    public event Action<string, bool>? PairingSubscription;

    public SnowRelay(byte[] privateKey)
    {
        byte[] derivation = [.. privateKey, .. "SendSnow / delivery session v1"u8];
        clientId = Convert.ToHexStringLower(SHA256.HashData(derivation))[..22];
        CryptographicOperations.ZeroMemory(derivation);
    }

    private static string Topic(string id) =>
        "sendsnow/v1/" + Convert.ToHexStringLower(SHA256.HashData(Encoding.ASCII.GetBytes(id)));

    public void Start(string id) => _ = Task.Run(() => RunAsync(Topic(id), lifetime.Token));
    public void Dispose()
    {
        stopping = true;
        // Give the last presence update and pairing unsubscribe a moment to leave.
        if (queue is { } outgoing)
        {
            outgoing.Writer.TryComplete();
            lifetime.CancelAfter(TimeSpan.FromSeconds(1));
        }
        else lifetime.Cancel();
    }

    public bool Publish(string peer, byte[] data, Action<bool>? onBrokerReceipt = null) =>
        queue?.Writer.TryWrite(new RelayCommand(new MqttApplicationMessageBuilder()
        .WithTopic(Topic(peer)).WithPayload(data).WithRetainFlag(false)
        .WithQualityOfServiceLevel(onBrokerReceipt == null ? MqttQualityOfServiceLevel.AtMostOnce :
            MqttQualityOfServiceLevel.AtLeastOnce).Build(), onBrokerReceipt)) == true;

    public void SetPairingAddress(string? address)
    {
        pairingAddress = address;
        // Queued commands also apply the latest subscription before publishing,
        // so a full queue cannot permanently drop a subscription change.
        queue?.Writer.TryWrite(new RelayCommand(null));
    }

    private async Task RunAsync(string inbox, CancellationToken stop)
    {
        int delay = 1;
        while (!stopping && !stop.IsCancellationRequested)
        {
            using var attempt = CancellationTokenSource.CreateLinkedTokenSource(stop);
            using var client = new MqttClientFactory().CreateMqttClient();
            string? subscribedAddress = null;
            string? subscribedTopic = null;
            var beforeReady = new Queue<(byte[] Bytes, MqttApplicationMessageReceivedEventArgs? Receipt)>();
            bool ready = false;
            Channel<RelayCommand>? outgoing = null;
            try
            {
                client.DisconnectedAsync += _ =>
                {
                    try { attempt.Cancel(); } catch (ObjectDisposedException) { }
                    return Task.CompletedTask;
                };
                client.ApplicationMessageReceivedAsync += async args =>
                {
                    var m = args.ApplicationMessage;
                    if (m.Retain) return;
                    if (m.Topic == inbox && m.Payload.Length is > 60 and < 4096)
                    {
                        var receipt = m.QualityOfServiceLevel == MqttQualityOfServiceLevel.AtLeastOnce ? args : null;
                        if (receipt != null) args.AutoAcknowledge = false;
                        if (attempt.IsCancellationRequested || stopping) return;
                        bool handled = false;
                        lock (beforeReady)
                        {
                            if (ready) handled = Packet?.Invoke(m.Payload.ToArray()) == true;
                            else if (beforeReady.Count < 1024) beforeReady.Enqueue((m.Payload.ToArray(), receipt));
                        }
                        if (handled && receipt != null) await receipt.AcknowledgeAsync(attempt.Token);
                    }
                    else if (!attempt.IsCancellationRequested && !stopping &&
                             Volatile.Read(ref subscribedAddress) is { } address &&
                             m.Topic == Volatile.Read(ref subscribedTopic) &&
                             m.Payload.Length is >= 96 and <= 160)
                        PairingPacket?.Invoke(address, m.Payload.ToArray());
                };
                var options = new MqttClientOptionsBuilder()
                    .WithClientId(clientId)
                    .WithProtocolVersion(MqttProtocolVersion.V311)
                    .WithWebSocketServer(ws => ws.WithUri(Endpoint).WithSubProtocols(["mqtt"]))
                    .WithTlsOptions(t => t.UseTls())
                    .WithCleanSession(false)
                    .WithKeepAlivePeriod(TimeSpan.FromSeconds(30))
                    .WithTimeout(TimeSpan.FromSeconds(12)).Build();
                using var deadline = CancellationTokenSource.CreateLinkedTokenSource(attempt.Token);
                deadline.CancelAfter(TimeSpan.FromSeconds(20));
                var connected = await client.ConnectAsync(options, deadline.Token);
                if (connected.ResultCode != MqttClientConnectResultCode.Success)
                    throw new IOException("Unable to connect.");
                var result = await client.SubscribeAsync(inbox, MqttQualityOfServiceLevel.AtLeastOnce, deadline.Token);
                if (result.Items.Count != 1 || result.Items.First().ResultCode != MqttClientSubscribeResultCode.GrantedQoS1)
                    throw new IOException("Unable to subscribe.");
                attempt.Token.ThrowIfCancellationRequested();
                outgoing = Channel.CreateBounded<RelayCommand>(64);
                queue = outgoing;
                delay = 1;
                Connection?.Invoke(true);
                var bufferedReceipts = new List<MqttApplicationMessageReceivedEventArgs>();
                lock (beforeReady)
                {
                    while (beforeReady.TryDequeue(out var frame))
                        if (Packet?.Invoke(frame.Bytes) == true && frame.Receipt is { } receipt) bufferedReceipts.Add(receipt);
                    ready = true;
                }
                foreach (var receipt in bufferedReceipts) await receipt.AcknowledgeAsync(attempt.Token);
                await ApplyPairingSubscription();
                await foreach (var command in outgoing.Reader.ReadAllAsync(attempt.Token))
                {
                    try
                    {
                        await ApplyPairingSubscription();
                        if (command.Message is { } message)
                        {
                            var receipt = await client.PublishAsync(message, attempt.Token);
                            command.BrokerReceipt?.Invoke(receipt.IsSuccess);
                        }
                    }
                    catch
                    {
                        command.BrokerReceipt?.Invoke(false);
                        throw;
                    }
                }
                await client.DisconnectAsync(new MqttClientDisconnectOptionsBuilder().Build(), attempt.Token);

                async Task ApplyPairingSubscription()
                {
                    string? desired = pairingAddress;
                    if (desired == subscribedAddress) return;
                    if (subscribedTopic is { } previousTopic)
                    {
                        Volatile.Write(ref subscribedAddress, null);
                        Volatile.Write(ref subscribedTopic, null);
                        await client.UnsubscribeAsync(new MqttClientUnsubscribeOptionsBuilder()
                            .WithTopicFilter(previousTopic).Build(), attempt.Token);
                    }
                    if (desired == null) return;
                    string topic = Topic(desired);
                    var subscription = await client.SubscribeAsync(topic,
                        MqttQualityOfServiceLevel.AtMostOnce, attempt.Token);
                    bool pairingSubscribed = subscription.Items.Count == 1 &&
                        subscription.Items.First().ResultCode == MqttClientSubscribeResultCode.GrantedQoS0;
                    if (pairingSubscribed)
                    {
                        Volatile.Write(ref subscribedTopic, topic);
                        Volatile.Write(ref subscribedAddress, desired);
                    }
                    PairingSubscription?.Invoke(desired, pairingSubscribed);
                }
            }
            catch (Exception error)
            {
                // No message contents, names or invite codes in diagnostics.
                System.Diagnostics.Debug.WriteLine($"SendSnow relay: {error.GetType().Name}");
            }
            finally
            {
                outgoing?.Writer.TryComplete();
                queue = null;
                if (outgoing != null)
                    while (outgoing.Reader.TryRead(out var remaining)) remaining.BrokerReceipt?.Invoke(false);
                if (!stopping && !stop.IsCancellationRequested) Connection?.Invoke(false);
            }
            if (stopping || stop.IsCancellationRequested) return;
            try { await Task.Delay(TimeSpan.FromSeconds(delay), stop); }
            catch (OperationCanceledException) { return; }
            delay = Math.Min(30, delay * 2);
        }
    }
}
