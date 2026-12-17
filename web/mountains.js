// Paint the landscape once per palette or layout change. Keep moving snow on a separate layer.
function landscape(canvas, mode, right) {
  const dpr = Math.min(3, devicePixelRatio)
  const {width:w, height:h} = canvas.getBoundingClientRect()
  canvas.width = Math.round(w*dpr)
  canvas.height = Math.round(h*dpr)
  const c = canvas.getContext('2d')
  c.scale(dpr,dpr)
  let seed = right ? 921 : 247
  function rnd() { seed = (seed * 16807) % 2147483647; return seed / 2147483647 }
  const [sky, peak, shade, mist, fir, snow, ice, base, orb] = {
    Sunset:[['#4e61cd','#9b8bea','#ffb3af','#ffe3bd'],'#fce5ff','#b299d6','#917cbb','#253f7f','#fff6fa','#ccdbfd','#a3befa','#fff6cf'],
    Day:[['#309ee4','#66c9ff','#a2e3ff','#ecfcff'],'#fcffff','#83bbee','#659ecb','#144573','#fff','#d9efff','#a6cef2','#fff9d3'],
    Night:[['#0c1241','#272a70','#5d58b7','#dfa3d2'],'#c9ccff','#6363ab','#424887','#182659','#ccdbff','#92b5f9','#5679ca','#f0f9ff']
  }[mode]
  function gradient(y,end,colors){
    const g = c.createLinearGradient(0,y,0,end)
    colors.forEach((v,i)=>g.addColorStop(i/(colors.length-1),v))
    return g
  }
  function disk(x,y,r,fill,ry=r) {
    c.fillStyle=fill;c.beginPath();c.ellipse(x,y,r,ry,0,0,Math.PI*2);c.fill()
  }
  function shape(points,color) {
    c.beginPath(); for(const [x,y] of points)c.lineTo(x,y)
    c.closePath();c.fillStyle=color;c.fill()
  }
  function line(a,b,color,width) {
    c.beginPath(); c.moveTo(...a); c.lineTo(...b); c.strokeStyle=color; c.lineWidth=width; c.stroke()
  }
  c.fillStyle=gradient(0,h*.66,sky);c.fillRect(0,0,w,h)
  const sunX=right?w*.78:w*.32, sunY=h*.305
  if (right || w/h>1.3) {
    c.save()
    c.globalAlpha=right?1:.45
    const glow=c.createRadialGradient(sunX,sunY,0,sunX,sunY,h*.42)
    glow.addColorStop(0,orb+'85');glow.addColorStop(1,orb+'00')
    disk(sunX,sunY,h*.42,glow)
    if(right)disk(sunX,sunY,h*.074,orb)
    c.restore()
  }
  if(mode!=='Day') for(let i=0;i<42;i++){
    const x=rnd()*w,y=rnd()*h*.38
    disk(x,y,.4+rnd()*.8,'#ffffffaa')
    if(i%10===0){
      disk(x,y,3,'#ffffffaf',.65);disk(x,y,.6,'#ffffffcf',4)
    }
  }
  for(let i=0;i<15;i++){
    const y=h*(.24+rnd()*.24)
    disk(rnd()*w,y,w*(.05+rnd()*.25), '#fff4f422',1+rnd()*3)
  }
  for(let i=0;i<9;i++){
    const x=w*(i-1)/6, y=h*(.29+rnd()*.24),r=h*(.16+rnd()*.24)
    c.save();c.globalAlpha=.72
    shape([[x-r,h*.69],[x,y],[x+r,h*.69]],shade)
    shape([[x-r,h*.69],[x,y],[x-r*.18,y+h*.14],[x-r*.11,y+h*.116],[x-r*.25,y+h*.26]],peak)
    shape([[x,y],[x+r*.34,y+h*.4*.34],[x+r*.16,y+h*.096]],ice)
    c.restore()
  }
  function hill(y,a,f,color,s=0){
    c.fillStyle=color;c.beginPath();c.moveTo(0,h)
    for(let i=0;i<=w+2;i+=2){
      const t=i/w
      const drifts = Math.sin(t*23+s)*.21+Math.sin(t*43-s*3)*.10+Math.sin(t*85+s)*.055
      c.lineTo(i,y+(Math.sin(t*f+s)+drifts)*a)
    }
    c.lineTo(w,h);c.fill()
  }
  hill(h*.59,h*.067,4,gradient(h*.5,h*.75,[mist,ice]),right?-1:2)
  function tree(x,y,t,col,details=false) {
    c.save();c.translate(x,y-t);c.scale(t/100,t/100)
    c.fillStyle=col;c.fillRect(-2,35,4,65)
    const n=details?6:4
    for(let i=0;i<n;i++){
      const a=i/(n-1), b=6+14*a, e=2+a*55, m=e+29+a*5
      const leaf=new Path2D()
      leaf.moveTo(0,e);leaf.quadraticCurveTo(b*.32,m-13,b,m-3)
      leaf.quadraticCurveTo(0,m+5,-b,m-3)
      leaf.quadraticCurveTo(-b*.24,m-15,0,e)
      c.fillStyle=col;c.fill(leaf)
      if(details) {
        const cap=new Path2D()
        cap.moveTo(0,e-1);cap.quadraticCurveTo(b*.4,m-14,b*.95,m-7)
        cap.quadraticCurveTo(b*.8,m-4,b*.46,m-6)
        cap.quadraticCurveTo(b*.14,m-4,-b*.1,m-5)
        cap.quadraticCurveTo(-b*.45,m,-b*.59,m-5)
        cap.quadraticCurveTo(-b*1.14,m,-b*.98,m-6)
        cap.quadraticCurveTo(-b*.28,m-14,0,e-1)
        c.fillStyle=ice;c.fill(cap)
        line([-b*.8,m-7],[-b*.42,m-13],snow,1.9)
      }
    }
    c.restore()
  }
  for(let j=0;j<3;j++){
    const col=[mist,fir+'91',fir][j]
    for(let i=0;i<w/3;i++){
      const x=rnd()*w
      tree(x,h*(.665+.048*j+.05*Math.sin(6*x/w+j)),h*(.05+rnd()*.12),col)
    }
  }
  hill(h*.703,h*.064,5,gradient(h*.66,h*.91,[ice,base]),right?1:4)
  // Two timber cottages with eaves, snow caps, lit panes and a chimney.
  function cottage(x,y,s){
    c.save();c.translate(x,y);c.scale(s,s)
    disk(11,2,70,'#182a6835',6)
    c.fillStyle='#653545';c.fillRect(-43,-30,49,32)
    c.fillStyle='#ad5852';c.fillRect(6,-30,39,32)
    for(let i=-26;i<1;i+=5)line([6,i],[45,i],'#77363f',.75)
    shape([[5,-30],[23,-55],[46,-30]],'#a8514a')
    c.fillStyle='#6d4058';c.fillRect(-24,-62,9,23)
    c.fillStyle=snow;c.fillRect(-26,-64,13,4)
    for(let i=0;i<13;i++)disk(-20+Math.sin(i/3)*4,-69-4*i,2+i*.45,'#ffffff28')
    shape([[-52,-27],[-31,-58],[24,-58],[5,-27]],'#543153')
    shape([[-55,-30],[-34,-60],[24,-60],[3,-30]],ice)
    line([-54,-30],[6,-30],snow,5)
    for(let i=0;i<14;i++)disk(-52+i*4,-30,4,snow,1+rnd()*3)
    line([4,-31],[24,-59],snow,7);line([24,-59],[49,-30],snow,7)
    c.fillStyle='#663345';c.fillRect(18,-21,12,22)
    for(const [a,b] of [[-35,-21],[-15,-21],[20,-40],[33,-20]]){
      c.save();c.shadowColor='#ffad41';c.shadowBlur=15;c.fillStyle='#ffe68d';c.fillRect(a,b,8,11);c.restore()
      line([a+4,b],[a+4,b+11],'#b8663b',1.2);line([a,b+5],[a+8,b+5],'#b8663b',1.2)
    }
    for(let i=0;i<10;i++)disk(-44+5.25*i,-27,1.2,'#ffec91')
    c.restore()
  }
  c.lineCap='round'
  if(right)cottage(w*.73,h*.678,Math.min(w/375,h/305))
  else cottage(w*.24,h*.638,Math.min(w/435,h/362))
  hill(h*.745,h*.046,4.4,gradient(h*.72,h*.9,[snow,base]),right?1:4)
  for(const [x,t] of (right?[[.95,.36],[.05,.34],[1,.48],[.13,.22]]:[[.05,.47],[.105,.23],[.96,.34],[.87,.22]]))tree(w*x,h*.77,h*t,fir,true)
  hill(h*.828,h*.046,4,gradient(h*.78,h,[snow,ice]),right?-.3:2.9)
  hill(h*.935,h*.065,4,gradient(h*.9,h,[snow,ice]),right?3.5:0)
  for(let i=0;i<130;i++)disk(rnd()*w,h*(.84+rnd()*.16),rnd()*1.7,'#ffffff99',rnd()*.85)
}
