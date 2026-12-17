(() => {
  // A small illustrated pose sheet keeps the chase lightweight on both screens.
  const art = {}
  for (const name of ['poses', 'sleep', 'yarn']) {
    const img = new Image()
    img.decoding = 'async'
    img.src = 'art/maple-' + name + '.webp'
    art[name] = img
  }
  Promise.allSettled(Object.values(art).map(img => img.decode())).then(() => {
    document.dispatchEvent(new Event('winter-art-ready'))
  })

  const clamp = x => Math.max(0, Math.min(1, x))
  const arc = x => 4*x*(1-x)
  const smooth = x => x*x*(3-2*x)
  // Paint each glazed dish once at retina resolution. Food is animated separately.
  function dish(colors){
    const tile = document.createElement('canvas')
    tile.width=240
    tile.height=120
    const g=tile.getContext('2d')
    g.setTransform(3,0,0,3,120,105)
    const oval=(x,y,w,h,fill)=>{
      g.fillStyle=fill
      g.beginPath()
      g.ellipse(x,y,w,h,0,0,Math.PI*2)
      g.fill()
    }
    const glaze=g.createLinearGradient(-34,0,34,10)
    colors.forEach((v,i)=>glaze.addColorStop(i/(colors.length-1),v))
    oval(0,-2,32,5,'#482337')
    const rim=new Path2D('M-28 -22 Q-30 -17 -34 -5 Q-35 3 0 3 Q35 3 34 -5 L28 -22Z')
    g.fillStyle=glaze
    g.fill(rim)
    g.lineWidth=1.4
    g.strokeStyle='#ffddae'
    g.stroke(new Path2D('M-33 -5 Q0 4 33 -5'))
    oval(0,-22,29,8,'#fff0c8')
    oval(0,-22,26,6.6,'#a35939')
    oval(0,-21,25,5.4,'#532c2b')
    oval(-21,-10,2,4.2,'#fff2ce99')
    oval(0,-7,4.1,2.7,'#fff1c9')
    for(let i=-1;i<=1;i++) oval(i*4.3,-12+i*i,1.7,1.9,'#fff1c9')
    return tile
  }
  const dishes=[
    dish(['#842039','#e54739','#fa8462','#c72532','#6e263b']),
    dish(['#274276','#317fbe','#76c5e0','#3478af','#243563'])
  ]
  const pointer = new Path2D('M0 0 L6 24 L12 15 L23 13 Z')
  const scoop = new Path2D('M-28 -5 L-56 -10 Q-62 -11 -62 -6 Q-62 -3 -59 -2 L-28 3 C-20 23 16 24 24 0 L25 -4 Z')
  const shine = new Path2D('M-24 0 Q-18 10 -5 11')
  function kibble(c,x,y,i,size){
    c.fillStyle=['#a54b25','#d77d30','#ffc873'][i%3]
    c.beginPath()
    c.ellipse(x,y,4.4*size,3.8*size,i,0,Math.PI*2)
    c.fill()
  }
  // Source rectangle in the 768px sheet, followed by width in stage coordinates.
  const poses = {
    sit:    [10,12,351,338,108],
    crouch: [384,110,384,229,125],
    bat:    [0,459,380,264,139],
    leap:   [384,408,384,285,159]
  }
  window.paintPet = (c, t, w, h, still, say) => {
    if (!w || !h || !art.poses.naturalWidth || !art.yarn.naturalWidth) return
    t = still ? 7.25 : t % 14
    const width = 250*w/h
    const ground = 209
    const left = width*.212, right = width-left
    const radius = 19, reach = 77
    c.scale(h/250,h/250)

    function shadow(x, spread, lift) {
      c.save()
      c.globalAlpha = .32*clamp(1-lift/84)
      c.fillStyle = '#44213c'
      c.beginPath()
      c.ellipse(x,ground,spread,spread*.15,0,0,Math.PI*2)
      c.fill()
      c.restore()
    }

    // The cursor carries a scoop, tips it over the dish and withdraws.
    // Time each pellet from the lip of the scoop to its final position.
    function breakfast(side, start){
      const age=t-start
      const dir=side?-1:1
      const bowl=side ? right+72 : left-72
      const retire=side?smooth(clamp((t-10.12)/.5)):0
      const reset=side?smooth(clamp((t-12.65)/.55)):0
      const amount=side ? 1-retire : 1-smooth(clamp((age-1.22)/.59))
      const enter=smooth(clamp(age/.48))
      const tip=smooth(clamp((age-.45)/.34))
      const leave=smooth(clamp((age-.84)/.42))
      const alpha=clamp(age/.13)*(1-leave)

      c.save()
      c.globalAlpha=1-retire+reset
      c.translate(bowl-dir*(retire-reset)*38,ground)
      c.scale(dir,1)
      c.fillStyle='#42233d55'
      c.beginPath()
      c.ellipse(0,0,36,6,0,0,Math.PI*2)
      c.fill()
      c.drawImage(dishes[side],-40,-35,80,40)
      const sx=-9+74*(1-enter)+37*leave
      const sy=-101-51*(1-enter)-43*leave
      const angle=1.08*(tip-leave)
      if(alpha>0){
        c.save()
        c.globalAlpha=alpha
        c.translate(sx,sy)
        c.rotate(angle)
        c.fillStyle=side?'#2657ac':'#bd2741'
        c.lineWidth=2
        c.strokeStyle='#ffedcd'
        c.stroke(scoop)
        c.fill(scoop)
        c.stroke(shine)
        c.restore()
      }
      for(let i=0;i<18;i++){
        const delay=.55+i*.013
        if(age<delay){
          if(alpha>0){
            c.save()
            c.globalAlpha=alpha
            c.translate(sx,sy)
            c.rotate(angle)
            kibble(c,(i*17%35-17)*(1-tip)+19*tip,-6-(i%3)*3,i,1)
            c.restore()
          }
        }else if(amount>0){
          const drop=clamp((age-delay)/.26)
          const px=i*17%41-20
          const py=-22-(i%3)*3+Math.abs(px)*.1
          kibble(c,9+(px-9)*drop,-94+(py+94)*drop*drop,i,amount)
        }
      }
      c.restore()
      if(alpha<=0)return
      const zoom=Math.max(1,Math.min(1.7,160/h))
      c.save()
      c.globalAlpha=alpha
      c.translate(bowl+dir*(sx-32*Math.cos(angle)),ground+sy-32*Math.sin(angle))
      c.scale(zoom,zoom)
      c.strokeStyle='white'
      c.fillStyle=side?'#2657ac':'#bd2741'
      c.lineWidth=2.6
      c.stroke(pointer)
      c.fill(pointer)
      const offset=side?-55:14
      c.beginPath()
      c.roundRect(offset,-23,side?44:56,24,12)
      c.fill()
      c.fillStyle='white'
      c.font='600 15px system-ui'
      c.textAlign='center'
      c.fillText(side?'Leo':'Maya',offset+(side?22:28),-6)
      c.restore()
    }
    breakfast(0,0)
    breakfast(1,4.82)
    const speech=clamp((t-6.02)/.23)*clamp((9.12-t)/.32)
    say('right','Meow! Maya already fed me 🐱',speech)

    // One mirrored sequence per throw. The yarn skips twice and slows on the rug.
    const returning = t >= 10.35
    const sign = returning ? -1 : 1
    const home = returning ? right : left
    const distance = right-left
    const age = t - (returning ? 11.07 : 2.48)
    const phase = (from,to) => clamp((age-from)/(to-from))
    const airborne = phase(0,1.31)
    const hop = phase(1.31,1.72)
    const skip = phase(1.72,1.93)
    const roll = phase(1.93,2.4)
    const travel = .78*airborne+.14*hop+.055*skip+.025*(2-roll)*roll
    const bx = home + sign*(reach + (distance-2*reach)*travel)
    const rise = 136*arc(airborne)+14*arc(hop)+3.6*arc(skip)

    const flight = phase(.49,1.95)
    const lift = 83*arc(flight)
    const lean = -6*arc(phase(-.42,-.07)) + 9*arc(phase(-.07,.19))
    const x = home + sign*(distance*flight + lean)
    shadow(x,44,lift)
    shadow(bx,radius*.92,rise)

    const eating=t>=1.02 && t<1.93
    const offered=t>=4.94 && t<8.9
    let pose = 'sit'
    if ((t>=10.35 && t<10.55) || (age>=-.42 && age<-.07)) pose='crouch'
    if (age>=-.07 && age<.19) pose='bat'
    if (age>=.19 && age<.49) pose='crouch'
    if (flight>0 && flight<1) pose='leap'
    if (age>=1.95 && age<2.23) pose='crouch'
    if (eating || (t>5.68 && t<6.03) || (t>=8.9 && t<9.22)) pose='crouch'
    const sleep = !returning && t>=9.22 && art.sleep.naturalWidth
    const facing = (t>.22 && t<1.93) ? -1 : offered ? 1 : flight===1 ? -sign : sign
    c.save()
    c.translate(x,ground-lift)
    c.scale(facing,1)
    if(sleep){
      c.drawImage(art.sleep,-73,-93,146,97)
    }else{
      const [sx,sy,sw,sh,width]=poses[pose]
      const height=width*sh/sw
      if(eating || (t>5.68 && t<6.03)){
        // Keep the paws on the rug while the muzzle dips to the rim.
        const bite=eating ? clamp((t-1.02)/.13)*clamp((1.93-t)/.15) : arc(clamp((t-5.68)/.35))
        c.translate(15+13*bite,0)
        c.rotate(bite*(.034*Math.sin(t*17)-.035))
        c.translate(-15,0)
      }
      if(pose==='leap'){
        c.translate(0,-height/2)
        c.rotate(Math.atan2(332*(2*flight-1), distance)*.52)
        c.translate(0,height/2)
      }
      c.drawImage(art.poses,sx,sy,sw,sh,-width/2,-height,width,height)
    }
    c.restore()
    c.save()
    c.translate(bx,ground-radius-rise)
    c.rotate((bx-left-reach)/radius)
    c.drawImage(art.yarn,24,0,102,100,-radius,-radius,2*radius,2*radius)
    c.restore()

  }
})()
