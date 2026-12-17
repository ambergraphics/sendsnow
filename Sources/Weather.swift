import Cocoa

// Opt-in for this session only. No location permission or IP geolocation.
// Open-Meteo's free endpoints are for non-commercial prototypes only.
final class SnowWeather: NSObject, NSMenuDelegate {
  private(set) var density: Int?
  private(set) var wind: Double = 0
  private(set) var temperature: Double?

  private struct Search: Decodable { let results: [City]? }
  private struct City: Decodable {
    let name: String
    let country: String?
    let latitude: Double
    let longitude: Double
  }
  private struct Forecast: Decodable { let current: Conditions }
  private struct Conditions: Decodable {
    let temperature_2m: Double
    let snowfall: Double
    let weather_code: Int
    let wind_speed_10m: Double
    let wind_direction_10m: Double
  }
  private var city: City?
  private var query: String?
  var onChange: (String, String) -> Void = { _, _ in }
  private var status = "Off" {
    didSet { onChange(city?.name ?? query ?? "", status) }
  }
  private var timer: Timer?
  private var task: URLSessionDataTask?
  private var generation = 0
  private let session = URLSession(configuration: .ephemeral)

  func menu() -> NSMenu {
    let menu = NSMenu(title: "Weather")
    menu.delegate = self
    menuNeedsUpdate(menu)
    return menu
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ text: String, _ selector: Selector?) {
      let item = menu.addItem(withTitle: text, action: selector, keyEquivalent: "")
      item.target = self
    }
    if let city { add([city.name, city.country].compactMap { $0 }.joined(separator: ", "), nil) }
    add(status, nil)
    menu.addItem(.separator())
    add("Choose a city…", #selector(choose))
    if query != nil {
      if task == nil { add("Refresh", #selector(refresh)) }
      add("Turn off weather", #selector(disable))
    }
    menu.addItem(.separator())
    add("Weather by Open-Meteo ↗", #selector(credit))
  }
  @objc private func credit() { NSWorkspace.shared.open(URL(string: "https://open-meteo.com/")!) }

  @objc private func choose() {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "Match local weather"
    alert.informativeText =
      "Open-Meteo receives your chosen city for lookup and its coordinates for updates every 30 minutes until you quit. Snow pauses when it isn’t snowing there."
    let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    input.placeholderString = "Try Bratislava"
    input.stringValue = query ?? ""
    alert.accessoryView = input
    alert.addButton(withTitle: "Turn On")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = input
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    sync(input.stringValue)
  }
  func sync(_ raw: String) {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    disable()
    guard !text.isEmpty else { return }
    query = text
    refresh()
  }
  @objc private func disable() {
    generation += 1
    task?.cancel()
    task = nil
    timer?.invalidate()
    timer = nil
    query = nil
    city = nil
    clear()
    status = "Off"
  }
  private func clear() {
    density = nil
    wind = 0
    temperature = nil
  }
  private func later(_ seconds: TimeInterval) {
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
      self?.refresh()
    }
  }
  @objc private func refresh() {
    guard let query, task == nil else { return }
    timer?.invalidate()
    status = "Updating…"
    if let city {
      request(
        "https://api.open-meteo.com/v1/forecast",
        [
          "latitude": String(city.latitude), "longitude": String(city.longitude),
          "current": "temperature_2m,snowfall,weather_code,wind_speed_10m,wind_direction_10m",
          "wind_speed_unit": "ms",
        ]
      ) { [weak self] (data: Forecast) in
        self?.apply(data.current)
      }
    } else {
      request(
        "https://geocoding-api.open-meteo.com/v1/search",
        ["name": query, "count": "1", "language": "en"]
      ) { [weak self] (data: Search) in
        guard let self else { return }
        guard let match = data.results?.first else {
          self.status = "City not found. Try a different spelling."
          return
        }
        self.city = match
        self.refresh()
      }
    }
  }

  private func request<T: Decodable>(
    _ endpoint: String, _ params: [String: String], result: @escaping (T) -> Void
  ) {
    var url = URLComponents(string: endpoint)!
    url.queryItems = params.map { URLQueryItem(name: $0.key, value: $0.value) }
    guard let address = url.url else {
      status = "Check the city name"
      return
    }
    generation += 1
    let id = generation
    task = session.dataTask(with: URLRequest(url: address, timeoutInterval: 12)) {
      [weak self] data, response, _ in
      DispatchQueue.main.async {
        guard let self, self.generation == id else { return }
        self.task = nil
        guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
          let decoded = try? JSONDecoder().decode(T.self, from: data)
        else {
          self.clear()
          self.status = "Weather unavailable · Retrying in 5 minutes"
          self.later(300)
          return
        }
        result(decoded)
      }
    }
    task?.resume()
  }

  private func apply(_ value: Conditions) {
    // WMO codes cover snowfall whose 15-minute accumulation rounds to zero.
    let byCode = [71: 0, 73: 1, 75: 2, 77: 0, 85: 0, 86: 2][value.weather_code] ?? -1
    let byAmount =
      value.snowfall >= 0.4 ? 2 : value.snowfall >= 0.1 ? 1 : value.snowfall > 0 ? 0 : -1
    let level = max(byCode, byAmount)
    density = level
    temperature = value.temperature_2m
    // Meteorological direction indicates where the wind comes from.
    wind = max(
      -220, min(220, -sin(value.wind_direction_10m * .pi / 180) * value.wind_speed_10m * 16))
    let label = ["No snow", "Light snow", "Snow", "Heavy snow"][level + 1]
    status = String(
      format: "%.1f °C · %@ · %.1f m/s", value.temperature_2m, label, value.wind_speed_10m)
    later(1800)
  }
}
