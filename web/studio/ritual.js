// A coffee invitation on two desktops. Everything runs on the
// caller's clock, including the steam and the particles, so pausing is lossless.
(() => {
  const tau = Math.PI * 2
  const clamp = x => Math.max(0, Math.min(1, x))
  const smooth = x => { x = clamp(x); return x*x*(3-2*x) }
  const colors = ['#ffb74b', '#ff7664', '#ffe184', '#ffd191']
  const glows = new Map()
  function halo(c, x, y, radius, color, alpha) {
    if (alpha <= 0) return
    let stamp = glows.get(color)
    if (!stamp) {
      stamp = document.createElement('canvas')
      stamp.width = stamp.height = 96
      const g = stamp.getContext('2d')
      const wash = g.createRadialGradient(48,48,0,48,48,48)
      wash.addColorStop(0, color)
      wash.addColorStop(.4, color+'7f')
      wash.addColorStop(1, color+'00')
      g.fillStyle = wash
      g.fillRect(0,0,96,96)
      glows.set(color,stamp)
    }
    const before = c.globalAlpha
    c.globalAlpha *= clamp(alpha)
    c.drawImage(stamp,x-radius,y-radius,radius*2,radius*2)
    c.globalAlpha = before
  }

  function oval(c, x, y, rx, ry, paint) {
    c.beginPath()
    c.ellipse(x,y,rx,ry,0,0,tau)
    c.fillStyle = paint
    c.fill()
  }

  function spark(c,x,y,r,paint) {
    c.beginPath()
    c.moveTo(x, y-r)
    for (let i=0; i<4; i++) {
      const a = i*Math.PI/2
      c.quadraticCurveTo(x,y,x+r*Math.cos(a),y+r*Math.sin(a))
    }
    c.fillStyle = paint
    c.fill()
  }

  function line(c,width,paint) {
    c.lineWidth = width
    c.strokeStyle = paint
    c.stroke()
  }

  const cups = ['red','blue'].map(color => {
    const image = new Image()
    image.decoding = 'async'
    image.onload = () => document.dispatchEvent(new Event('winter-art-ready'))
    image.src = 'art/cocoa-' + color + '.webp'
    return image
  })

  // Wisps rise in world coordinates, lagging slightly behind the raised cup.
  function steam(c,t,x,y){
    c.save()
    c.translate(x,y)
    const mist = c.createLinearGradient(0,0,0,-49)
    mist.addColorStop(0,'#fff6dc00')
    mist.addColorStop(.24,'#fff7eac9')
    mist.addColorStop(.65,'#fff9ee88')
    mist.addColorStop(1,'#fffaef00')
    for(let i=-1;i<=1;i++){
      const phase=t*tau*5/14+i*1.52
      const origin=i*13
      const bend=6*Math.sin(phase)
      c.beginPath()
      c.moveTo(origin,0)
      c.bezierCurveTo(origin-10,-18,origin+14+bend,-20,origin+bend,-34)
      c.quadraticCurveTo(origin-7+bend,-43,origin+4*Math.cos(phase),-51)
      line(c,2.4+.6*Math.sin(phase),mist)
    }
    c.restore()
  }

  function mug(c, t, blue, warm, reach) {
    const image = cups[Number(blue)]
    if(!image.complete || !image.naturalWidth)return
    const h = 113
    const w = h*image.naturalWidth/image.naturalHeight
    // Both cups land together. The rims meet at the centre regardless of screen width.
    const show = smooth((t-.1)/.4)*smooth((14-t)/.55)
    if(!show)return
    const lift = smooth((t-6.1)/.58)*smooth((8.36-t)/.62)
    const travel = smooth((t-6.37)/.87)*smooth((8.19-t)/.89)
    const dx = (reach-39.5)*travel
    const dy = -43*lift-22*(1-smooth((t-.1)/.51))+3*Math.sin(Math.PI*clamp((t-.61)/.18))
    c.save()
    c.globalAlpha *= show
    // Keep the contact shadow anchored to the table as the mug rises.
    oval(c,-2,0,43+6*lift,5,'rgba(32,28,58,'+(.3-.16*lift)+')')
    if(lift<.35)oval(c,-1,-1,25,2.4,'rgba(39,20,36,'+(.35-lift)+')')
    halo(c,dx,dy-40,102,'#ffc272',warm*.36)
    c.save()
    c.translate(dx,dy)
    c.rotate(travel*.08)
    c.drawImage(image,-w*.59,-h*.95,w,h)
    c.restore()
    steam(c,t+(blue ? .44 : 0),dx+5*travel,dy-h*.77)
    c.restore()
  }

  // Points along one half of a heart, sampled at uniform arc lengths so the
  // two sparks travel together and don't bunch up around the lobes.
  const trail = []
  let length = 0
  for(let i=0;i<=120;i++){
    const a = Math.PI*(1-i/120)
    const x = 16*Math.sin(a)**3
    const y = -13*Math.cos(a)+5*Math.cos(a*2)+2*Math.cos(a*3)+Math.cos(a*4)
    if (i) length += Math.hypot(x-trail[i-1].x,y-trail[i-1].y)
    trail.push({x,y,length})
  }
  const half = Array.from({length:41},(_,i)=>{
    const d = length*i/40
    const j = Math.max(1,trail.findIndex(p=>p.length>=d))
    const a = trail[j-1], b = trail[j]
    const f = (d-a.length)/(b.length-a.length)
    return {x:(a.x+(b.x-a.x)*f)*4.65,y:(a.y+(b.y-a.y)*f)*4.65}
  })

  window.paintRitual = (c,time,w,h,still=false,say) => {
    if(!w || !h) return
    const t = still ? 11.6 : time % 14
    if(still || t<3.45){
      say?.('left','Coffee break?',still ? 1 : smooth((t-.7)/.24)*smooth((3.45-t)/.25))
    }else{
      say?.('right','Calling you ♥',smooth((t-3.45)/.24)*smooth((6.22-t)/.25))
    }
    const width = w*300/h
    const fade = smooth((14-t)/1.45)
    const arrival = smooth((t-8.3)/1.05)
    const trace = smooth((t-9.35)/1.8)
    const joined = smooth((t-10.87)/.48)
    const pulse = 1+.08*Math.sin(t*4.4)*joined
    c.save()
    c.scale(h/300,h/300)
    c.lineCap=c.lineJoin='round'
    c.translate(width/2,0)

    // The catenary crosses the gap. A warm flash runs from each end to the knot.
    const span = width*.455
    const sag = u=>28+38*(1-u*u)
    c.beginPath()
    c.moveTo(-span,28)
    c.quadraticCurveTo(0,104,span,28)
    line(c,2.8,'#2d2949')
    const bulbs=width>960?11:8
    for(const side of [-1,1]){
      c.save()
      c.scale(side===1?-1:1,1)
      for(let i=0;i<bulbs;i++){
        const u=(i+.5)/bulbs
        const x=(u-1)*span, y=sag(u-1)
        const bright=smooth((t-u*1.9)/.3)*smooth((14-t)/1.2)
        const col=colors[i%4]
        c.save()
        c.translate(x,y)
        c.rotate(.12*Math.sin(i*3+t*tau*4/14))
        c.fillStyle='#3d3551'
        c.fillRect(-3.6,-1,7.2,10)
        oval(c,0,14,6,8,'#ffdcc995')
        c.globalAlpha=bright
        halo(c,0,14,36,col,.85+.14*Math.sin(i+t*3))
        oval(c,0,14,6.4,8.2,col)
        oval(c,0,13,4.2,6,'#fffbd8')
        if (i%2===0) spark(c,0,14,13+3*Math.sin(i+t*3),'#fff9cc')
        c.restore()
      }
      c.translate(-width*.228,249)
      mug(c,t,side===1,joined*fade,width*.228)
      c.restore()
    }

    const clink=clamp((t-7.22)/.48)
    if(clink>0 && clink<1){
      const shine=Math.sin(Math.PI*clink)
      halo(c,0,136,42,'#ffe184',shine)
      for(let i=-1;i<=1;i++)spark(c,i*32*clink,136-(35-14*Math.abs(i))*clink,9*shine,'#fff8b6')
    }
    c.globalAlpha=fade
    const center=151+4*Math.sin(t*1.75)
    if (arrival>0 && trace<1) {
      for (const side of [-1,1]) {
        for(let i=13;i>=0;i--){
          const f=clamp(arrival-i*.018)
          const x=side*width*.228*(1-f)
          const y=159+(center+half[0].y-159)*f-60*Math.sin(f*Math.PI)
          const intensity=(1-i/14)*smooth((1-trace)*4)
          c.globalAlpha=fade*intensity
          halo(c,x,y,23,'#ff9b48',.65)
          spark(c,x,y,i?5:15,'#fff8b6')
        }
      }
    }

    if(trace>0) {
      c.translate(0,center)
      c.scale(pulse,pulse)
      c.globalAlpha=fade*joined
      halo(c,0,3,136,'#ff7b51',.63)
      // Warm red centre gives the heart a silhouette on the white page.
      c.beginPath()
      for(const p of half)c.lineTo(p.x,p.y)
      for(let i=half.length-1;i>=0;i--)c.lineTo(-half[i].x,half[i].y)
      const rose=c.createLinearGradient(0,-55,0,76)
      rose.addColorStop(0,'#ff8b67')
      rose.addColorStop(.65,'#ef3548')
      rose.addColorStop(1,'#c4163e')
      c.fillStyle=rose
      c.fill()
      spark(c,-33,-25,14,'#fff8d8')
      spark(c,-18,-37,6,'#fff8d8')
      for(const side of [-1,1]){
        c.globalAlpha=fade
        const end=Math.floor(trace*40)
        c.beginPath()
        for(let i=0;i<=end;i++)c.lineTo(half[i].x*side,half[i].y)
        line(c,7,'#ef612aa8')
        line(c,3,'#ffc24d')
        for(let i=0;i<=end;i+=2){
          const x=half[i].x*side, y=half[i].y
          const twinkle=Math.sin(t*5+i*1.5)
          if (i%4===0) halo(c,x,y,16,'#ffad3d',.95)
          spark(c,x,y,i%4===0?8+twinkle*3:4,'#fffad4')
        }
        if(!joined){
          const tip=half[end]
          halo(c,tip.x*side,tip.y,28,'#ffae43',1)
          spark(c,tip.x*side,tip.y,15,'#fffbd9')
        }
      }
      for(let i=0;i<22;i++){
        const f=(t*.42+i*.618)%1, a=i*2.4
        const x=Math.cos(a)*(85+f*37), y=Math.sin(a)*(64+f*26)-f*12
        c.globalAlpha=fade*joined*Math.sin(Math.PI*f)
        spark(c,x,y,4+i%6,'#ffac34')
        spark(c,x,y,2+i%4,'#fff4af')
      }
    }
    c.restore()
  }
})()
