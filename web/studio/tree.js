(() => {
  const fir = new Image()
  fir.decoding = 'async'
  fir.onload = () => document.dispatchEvent(new Event('winter-art-ready'))
  fir.src = 'art/shared-fir.webp'

  const clamp = n => Math.min(1, Math.max(0, n))
  const smooth = n => { n = clamp(n); return n*n*(3-2*n) }
  const tau = 2*Math.PI

  // Cache the little glass ornaments and soft light. Each pair of screens
  // shares the same branch coordinates and the same animation clock.
  function stamp(draw) {
    const canvas = document.createElement('canvas')
    canvas.width = canvas.height = 96
    const c = canvas.getContext('2d')
    c.translate(48,48)
    c.scale(3,3)
    draw(c)
    return canvas
  }
  function dot(c,x,y,r,color) {
    c.fillStyle=color
    c.beginPath()
    c.arc(x,y,r,0,tau)
    c.fill()
  }
  const glow = stamp(c => {
    const gradient = c.createRadialGradient(0,0,0,0,0,16)
    gradient.addColorStop(0,'#fffada')
    gradient.addColorStop(.28,'#ffcb57a0')
    gradient.addColorStop(1,'#ff7b1300')
    c.fillStyle=gradient
    c.fillRect(-16,-16,32,32)
  })
  const ornaments = [
    ['#ffbb83','#f92f39','#8a0926'],
    ['#ecffff','#44b8ff','#123388'],
    ['#fff8cb','#ffb627','#ae400d']
  ].map(([light,mid,dark])=>stamp(c=>{
    c.fillStyle='#ffcb70'
    c.fillRect(-3,-14,6,6)
    const glass = c.createRadialGradient(-4,-5,1,0,0,11)
    glass.addColorStop(0,light)
    glass.addColorStop(.42,mid)
    glass.addColorStop(.88,dark)
    glass.addColorStop(1,light)
    dot(c,0,1,11,glass)
    dot(c,-4,-4,2.4,'#fffada')
    dot(c,5,7,1.3,light)
  }))
  const star = new Path2D()
  for(let i=0;i<10;i++){
    const r=i%2?9:20
    star.lineTo(r*Math.sin(tau*i/10),-r*Math.cos(tau*i/10))
  }
  star.closePath()
  const pointer = new Path2D('M0 0 L6 24 L12 15 L23 13 Z')
  function cursor(c,x,y,side,alpha,scale) {
    c.save()
    c.translate(x,y)
    c.scale(scale,scale)
    c.globalAlpha=alpha
    c.fillStyle=side ? '#2657ac' : '#bd2741'
    c.lineWidth=2.6
    c.strokeStyle='white'
    c.stroke(pointer)
    c.fill(pointer)
    const offset=side ? 12 : -56
    c.beginPath()
    c.roundRect(offset,16,side ? 44 : 56,24,12)
    c.fill()
    c.fillStyle='white'
    c.font='600 15px system-ui'
    c.textAlign='center'
    c.fillText(side ? 'Leo' : 'Maya',offset+(side ? 22 : 28),33)
    c.restore()
  }

  // Height is measured from the tip. X is a fraction of the full tree width.
  const places = [[-.18,144,0],[.15,112,1],[.22,159,2],[-.08,79,1],[.012,126,0],[-.06,174,2]]
  const lamps = []
  for(let row=0;row<3;row++){
    const count=5+row*4
    for(let i=0;i<count;i++){
      const u=2*i/(count-1)-1
      lamps.push([u*(.29-.079*row),154-48*row-18*u*u-8*u])
    }
  }

  window.paintTree = (c,time,w,h,still=false) => {
    if(!w || !h || !fir.naturalWidth)return
    const t=still ? 11.6 : time%14
    const width=w*300/h
    const treeWidth=218*fir.naturalWidth/fir.naturalHeight
    const centers=[width*.245,width*.755]
    const fade=smooth((14-t)/.8)
    c.save()
    c.scale(h/300,h/300)
    c.translate(0,52)
    c.lineJoin='round'
    for(const center of centers){
      c.beginPath()
      c.ellipse(center,211,treeWidth*.43,9,0,0,tau)
      c.fillStyle='#27204242'
      c.fill()
      c.drawImage(fir,center-treeWidth*.5,0,treeWidth,218)
    }

    // One drag, one short glimmer across the gap, then a matching bauble
    // settles on the other desktop. Alternate authors for each turn.
    places.forEach(([u,y,color],i)=>{
      const age=t-.15-i*1.35
      if(age<=0)return
      const side=i%2
      const dir=side ? 1 : -1
      const x=centers[side]+u*treeWidth
      const twin=centers[1-side]+u*treeWidth
      const drag=smooth(age/.73)
      const dx=x+(1-drag)*(dir*width*.112-u*treeWidth)
      const dy=y+(110-y)*(1-drag)-30*Math.sin(drag*Math.PI)
      c.globalAlpha=fade*smooth(age/.18)
      c.drawImage(ornaments[color],dx-16,dy-16,32,32)
      if(age<1.17){
        const away=smooth((age-.76)/.41)
        cursor(c,dx+dir*(6+away*26),dy+4+away*11,side,
          smooth(age/.13)*(1-away),Math.max(1,146/h))
      }
      const transfer=(age-.73)/.47
      if(transfer>0 && transfer<1.2){
        for(let j=0;j<6;j++){
          const f=transfer-j*.038
          if(f<=0 || f>=1)continue
          const px=x+(twin-x)*f, py=y-42*Math.sin(f*Math.PI)
          c.globalAlpha=1-j/6
          if(!j)c.drawImage(glow,px-23,py-23,46,46)
          dot(c,px,py,4-j*.49,'#fff6bb')
        }
      }
      const appear=smooth((age-1.11)/.24)
      if(appear){
        const r=16*appear
        c.globalAlpha=fade
        c.drawImage(ornaments[color],twin-r,y-r,2*r,2*r)
      }
    })

    // Warm lights climb the boughs, finishing at both treetops together.
    if(t>8.15)for(const center of centers){
      lamps.forEach(([u,y],i)=>{
        const light=smooth((t-8.15-i*.057)/.19)*fade
        if(!light)return
        const x=center+u*treeWidth
        const glint=1+.18*Math.sin(t*4+i*2)
        c.globalAlpha=light
        c.drawImage(glow,x-11,y-11,22,22)
        dot(c,x,y,2.65*glint,'#fffad3')
      })
      const light=smooth((t-9.78)/.38)*fade
      if(!light)continue
      c.save()
      c.translate(center,-1)
      c.globalAlpha=light
      const r=50+7*Math.sin(t*4)
      c.drawImage(glow,-r,-r,r*2,r*2)
      c.strokeStyle='#c77718'
      c.lineWidth=2
      c.fillStyle='#ffdd52'
      c.stroke(star)
      c.fill(star)
      c.scale(.64,.64)
      c.fillStyle='#fff9ce'
      c.fill(star)
      c.restore()
    }
    c.restore()
  }
})()
