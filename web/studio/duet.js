(() => {
  // Keep the last painted frame while the browser is moving the page.
  const reduced = matchMedia('(prefers-reduced-motion: reduce)')
  const scenesToSync = []
  let scrollTimer
  function syncAll(){
    for(const sync of scenesToSync) sync()
    document.dispatchEvent(new CustomEvent('snow-scroll',{detail:scrollTimer!==undefined}))
  }
  window.addEventListener('scroll', () => {
    const wasScrolling = scrollTimer !== undefined
    clearTimeout(scrollTimer)
    scrollTimer = setTimeout(() => {
      scrollTimer = undefined
      syncAll()
    }, 140)
    if(!wasScrolling) syncAll()
  }, {passive:true})
  document.addEventListener('visibilitychange',syncAll)
  reduced.addEventListener('change',syncAll)

  // The head and scarf stay together as a piece of the original painting.
  const art={}
  for(const name of ['frostman','powder']){
    const image=new Image()
    image.decoding='async'
    image.src='art/'+name+'.webp'
    art[name]=image
  }

  for(const root of document.querySelectorAll('.laptops')){
  const kind=root.dataset.story
  const story={pet:window.paintPet,ritual:window.paintRitual,tree:window.paintTree}[kind]
  root.setAttribute('role','img')
  const duet=root.id==='duet'
  if(duet) root.setAttribute('aria-label','Maya throws a snowball from her Windows laptop to Leo’s Mac and knocks down his snowman. Leo rebuilds him and sends a snowball back with a note wishing her a great day. Maya types “See you tonight!” on her laptop.')
  const display=`<div class="display">
    <div class="landscape"><img loading="lazy" decoding="async" alt="" src="art/screens/${kind}.webp"></div>
    <i class="hinge"></i>
  </div>`
  root.innerHTML = `<div class="pair">
    ${display}${display}
    <canvas class="flight"></canvas>
    <div class="wish" hidden></div>
  </div>
  <div class="people">
    <div class="person"><img loading="lazy" decoding="async" alt="" src="art/maya.webp">${duet?'<span>Maya<small>Windows</small></span>':'Maya'}</div>
    <div class="person"><img loading="lazy" decoding="async" alt="" src="art/leo.webp">${duet?'<span>Leo<small>Mac</small></span>':'Leo'}</div>
  </div>`

  const layer = root.querySelector('.flight')
  const scenes = root.querySelectorAll('.landscape')
  const wish = root.querySelector('.wish')
  let previousOpacity, previousText, previousSide
  let speaking=false
  function say(side,text,opacity=1){
    const value=clamp(opacity)
    if(!value || !text)return
    speaking=true
    if(wish.hidden)wish.hidden=false
    if(previousSide!==side){
      previousSide=side
      wish.classList.toggle('right',side==='right')
    }
    if(previousText!==text){
      previousText=text
      wish.textContent=text
      if(text.endsWith('♥')){
        const heart=document.createElement('b')
        heart.textContent='♥'
        wish.replaceChildren(text.slice(0,-1),heart)
      }
    }
    if(previousOpacity===value)return
    previousOpacity=value
    wish.style.opacity=value
    wish.style.transform='translateX(-50%) scale('+(.9+.1*value)+')'
  }
  const c = layer.getContext('2d')
  const clamp = n => Math.max(0, Math.min(1,n))
  const easeOut = t => 1-(1-clamp(t))**3
  const TAU = Math.PI*2
  let width, height, size, visible = false, frame, last, elapsed = 0, snowfall = 0, screens

  function disk(x,y,r,fill,ry=r) {
    c.beginPath()
    c.ellipse(x,y,r,ry,0,0,TAU)
    c.fillStyle=fill
    c.fill()
  }

  function paint(image,x,y,h,anchor=.5){
    if(!image.naturalWidth || h<=0)return
    const w=h*image.naturalWidth/image.naturalHeight
    c.drawImage(image,x-w/2,y-h*anchor,w,h)
  }

  function snowman(scale,tilt) {
    if(scale<=0 || !art.frostman.naturalWidth)return
    c.save()
    c.translate(width*.695,height*.87)
    c.scale(size*scale,size*scale)
    disk(5,0,39,'#43488438',5)
    disk(1,0,26,'#47447744',3)
    c.rotate(tilt)
    paint(art.frostman,13,3,118,1)
    c.restore()
  }

  function ball(x,y,r,heart,angle=0) {
    if(r<.2 || !art.powder.naturalWidth)return
    c.save()
    c.translate(x,y)
    c.rotate(angle)
    c.scale(r,r)
    paint(art.powder,0,0,2.1)
    if(heart){
      c.fillStyle='#be1c33'
      c.beginPath()
      c.moveTo(0,.51)
      c.bezierCurveTo(-1,-.15,-.39,-.77,0,-.34)
      c.bezierCurveTo(.39,-.77,1,-.15,0,.51)
      c.fill()
    }
    c.restore()
  }

  // Roll the reply up beside the rebuilt snowman.
  const replyX=.625

  // Each shot follows a parabola. A short trail marks its direction across the gap.
  function shot(t,returning) {
    const start=returning ? replyX : .285
    const end=returning ? .285 : .695-23*size/width
    function position(u) {
      return [
        (start+(end-start)*u)*width,
        height*(.79-(returning ? .09 : .14)*u-1.82*u*(1-u))
      ]
    }
    for(let i=1;i<13;i++){
      const u=t-.017*i
      if(u<=0)break
      const [x,y]=position(u)
      disk(x,y,size*(3-i*.19),'#ffffffda')
    }
    const [x,y]=position(t)
    ball(x,y,size*(20+9*Math.sin(Math.PI*t)),returning,(returning?-.25:1)*TAU*t)
  }

  // A glancing hit sheds snow locally. The crumbs fall to the ground
  // and lose their horizontal speed on contact instead of rebounding.
  function crumbs(age,x,y,direction){
    if(age<0 || age>1.3)return
    c.save()
    c.globalAlpha*=clamp((1.3-age)/.55)
    for(let i=0;i<18;i++){
      const t=Math.max(0,age-.019*(i%5))
      const r=1+(i*7%11)*.4
      const floor=(i%5)-r
      const lift=13+i*29%64
      const landing=(lift+Math.sqrt(lift*lift+1400*(floor-y)))/700
      const flight=Math.min(t,landing)
      const dx=(direction*19+Math.sin(7*i)*46)*(flight+.075*easeOut((t-landing)/.22))
      const py=y+flight*(350*flight-lift)
      if(i%3===0)paint(art.powder,x+dx,py,2*r)
      else disk(x+dx,py,r*.53,i%4?'#fffaf1':'#cbdcf5')
    }
    c.restore()
  }

  // Local coordinates in the painting. A jagged seam under the scarf lets
  // the head tip off while the weighted base stays put in the snow.
  const crown=new Path2D('M-60 -130 H75 V-28 L24 -31 L11 -35 L3 -44 L-1 -51 L-13 -50 L-20 -54 L-60 -54 Z')
  const base=new Path2D(crown)
  base.rect(-60,-130,135,150)
  const smooth=t=>{ const x=clamp(t); return x*x*(3-2*x) }
  const pointer=new Path2D('M0 0 L6 24 L12 15 L23 13 Z')
  function leo(x,y,opacity,pressed){
    if(opacity<=0)return
    c.save()
    c.globalAlpha=opacity
    c.translate(x,y)
    const zoom=Math.max(1, .61/size)*(pressed ? .93 : 1)
    c.scale(zoom,zoom)
    c.lineWidth=3
    c.strokeStyle='white'
    c.fillStyle='#2756b1'
    c.stroke(pointer)
    c.fill(pointer)
    c.beginPath()
    const labelY=size<.62?-17:18
    c.roundRect(12,labelY,42,22,10)
    c.fill()
    c.fillStyle='white'
    c.font='600 14px system-ui'
    c.textAlign='center'
    c.fillText('Leo',33,labelY+16)
    c.restore()
  }

  // Keep both bubbles on Maya’s screen.
  let maya,reply
  function replyToLeo(t,still){
    if(!reply){
      reply=document.createElement('span')
      reply.className='wish maya-reply'
      reply.textContent='See you tonight!'
      maya=document.createElement('span')
      maya.className='note-pointer'
      maya.innerHTML='<svg viewBox="-2 -2 28 28"><path d="M0 0 6 24 12 15 23 13Z"/></svg><span>Maya</span>'
      wish.parentNode.append(reply,maya)
    }
    const age=still?3:t-9.15
    const approach=smooth(age/.8)
    const exit=smooth((age-1.67)/.38)
    const tap=Math.max(0,1-Math.abs(age-1.6)/.15)
    maya.style.opacity=smooth(age/.25)*(1-exit)
    maya.style.transform='translate('+(-12*(1-approach)-6*exit)+'cqw,'+
      (5*(1-approach)+3*exit)+'cqw) scale('+(1-.2*tap)+')'
    const appear=smooth((age-.66)/.26)
    reply.style.opacity=appear*(1-smooth((age-4.1)/.4))
    reply.style.transform='translate(-50%,-50%) scale('+(.86+.14*appear-.05*tap)+')'
  }

  const rebuilt=3.55
  function collapse(age){
    if(age<0 || age>=rebuilt || !art.frostman.naturalWidth)return
    c.save()
    c.translate(width*.695,height*.87)
    c.scale(size,size)
    // Leo steadies the base, then drags the detached head back into place.
    const roll=smooth((age-1.11)/.49)
    const reach=smooth((age-1.60)/.5)
    const lift=smooth((age-2.10)/.97)
    // Pivot about the centre of the bottom ball, with a little rolling slip.
    const tip=Math.min(age,.42)
    const lean=.02+.89*tip+1.3*tip*tip
    const shift=15*lean
    const loose=Math.max(0,age-.42)
    const settle=easeOut(loose/.36)
    disk((shift+4)*(1-roll)+5*roll,0,37,'#43488438',5)
    c.save()
    c.translate((shift+4*settle)*(1-roll),-25+settle*(1-roll))
    c.rotate((lean+.17*settle)*(1-roll))
    c.translate(0,25)
    c.clip(base,'evenodd')
    paint(art.frostman,13,3,118,1)
    c.restore()

    // At separation the head inherits the velocity of the rotating body.
    // It falls until it meets the snow, then slides only a few centimetres.
    const drop=Math.min(loose,.335)
    const slide=easeOut((loose-.335)/.32)
    const x=(shift+50*Math.sin(lean)+100*drop+9*slide)*(1-lift)
    const y=(-25-50*Math.cos(lean)+drop*(59+205*drop)+slide)*(1-lift)-75*lift-42*Math.sin(Math.PI*lift)
    disk(x+3,1,29,'rgba(61,74,133,'+(.18*settle*(1-lift))+')',4)
    c.save()
    c.beginPath()
    c.rect(-60,-140,225,144)
    c.clip()
    c.translate(x,y)
    c.rotate((lean+1.65*drop+.24*slide)*(1-lift))
    c.translate(0,75)
    c.clip(crown)
    paint(art.frostman,13,3,118,1)
    c.restore()
    // A ridge of loose snow stays along the break and the landing spot.
    if(loose>0){
      const cover=clamp(loose/.24)*(1-roll)
      paint(art.powder,31,-30,16*cover)
      paint(art.powder,29,-39,10*cover)
      paint(art.powder,32,-21,14*cover)
      const spill=clamp((loose-.16)/.27)*(1-smooth((age-2.18)/.85))
      for(let i=0;i<11;i++){
        const radius=4+(i*7%5)
        paint(art.powder,47+i*6.5,-radius*.6+3*Math.sin(i*4),2*radius*spill)
      }
    }
    crumbs(age,-22,-54,1)
    crumbs(loose-.035,31,-36,1)
    crumbs(loose-.335,81,-4,1)
    const arrive=smooth((age-.72)/.39)
    const leave=smooth((age-3.1)/.45)
    const pointerX=103*(1-arrive)+(26-13*roll)*arrive*(1-reach)+(x+14)*reach+46*leave
    const pointerY=-93*(1-arrive)-36*arrive*(1-reach)+(y-5)*reach-12*Math.sin(reach*Math.PI)+18*leave
    leo(pointerX,pointerY,arrive*(1-leave),(age>1.11&&age<1.6)||(age>2.1&&age<3.07))
    c.restore()
  }

  // Static seeds and one fill per depth layer keep the flurry cheap.
  const layers=Array.from({length:5}, (_,depth)=>({
    depth, flakes:Array.from({length:22},(_,index)=>{
      const seed=1+depth+index*5
      return {x:(seed*.618034)%1, y:(seed*.73205)%1, phase:seed, star:seed%13===0}
    })
  }))
  function flurries(){
    c.save()
    c.clip(screens, 'evenodd')
    c.fillStyle='#fff'
    for(const {depth,flakes} of layers){
      const r=size*(.55+depth*.33)
      const fall=snowfall*(.04+depth*.013)
      c.globalAlpha=.54+.22*Math.sin(snowfall*1.6+depth)+depth*.035
      c.beginPath()
      for(const flake of flakes){
        const x=width*flake.x+size*(4+depth)*Math.sin(snowfall*.74+flake.phase)
        const y=height*((flake.y+fall)%1)
        if(flake.star){
          c.moveTo(x+r*.54,y)
          c.ellipse(x,y,r*.54,r*2.7,0,0,TAU)
          c.moveTo(x+r*1.98,y)
          c.ellipse(x,y,r*1.98,r*.55,0,0,TAU)
        }else{
          c.moveTo(x+r,y)
          c.arc(x,y,r,0,TAU)
        }
      }
      c.fill()
    }
    c.restore()
  }

  function draw(){
    if(!screens)return
    const t=elapsed
    const still=reduced.matches
    c.clearRect(0,0,width,height)
    c.lineCap=c.lineJoin='round'
    const impact=2.3
    const replyStart=6.85
    const returnImpact=8.1
    if(!story || kind==='tree')flurries()
    if(story){
      c.save()
      speaking=false
      story(c,t,width,height,still,say)
      if(!speaking && !wish.hidden)wish.hidden=true
      c.restore()
      return
    }
    if(t<impact || t>=impact+rebuilt)snowman(1,Math.sin(t*3)*.035)
    if(still)shot(.45,true)
    else if(t<1.1)ball(width*.285,height*.79,20*size*easeOut(t/.45),false)
    else if(t<impact)shot((t-1.1)/1.2,false)
    else if(t<replyStart)ball(width*replyX,height*.79,20*size*easeOut((t-5.86)/.62),true)
    else if(t<returnImpact)shot((t-replyStart)/1.25,true)
    collapse(t-impact)
    if(t>=returnImpact){
      c.save()
      c.translate(width*.285,height*.87)
      c.scale(size,size)
      crumbs(t-returnImpact,0,-41,-1)
      c.restore()
    }
    const opacity=still?1:clamp((t-returnImpact)/.26)*clamp((13.5-t)/.35)
    if(opacity>0){
      say('left','Go easy on him! Have a great day',opacity)
    }
    else if(!wish.hidden)wish.hidden=true
    if(still || t>9.15 || reply)replyToLeo(t,still)
  }

  function layout(){
    const ratio=Math.min(2,devicePixelRatio)
    const w=layer.clientWidth, h=layer.clientHeight
    if(!w||!h)return
    if(width===w && height===h && layer.width===Math.round(w*ratio))return
    width=w
    height=h
    size=Math.min(height/241,width/420)
    layer.width=Math.round(width*ratio)
    layer.height=Math.round(height*ratio)
    c.scale(ratio,ratio)
    const bounds=layer.getBoundingClientRect()
    const sx=width/bounds.width, sy=height/bounds.height
    screens=new Path2D()
    for(const scene of scenes){
      const box=scene.getBoundingClientRect()
      const x=(box.left-bounds.left)*sx, y=(box.top-bounds.top)*sy
      const w=box.width*sx, h=box.height*sy
      screens.roundRect(x,y,w,h,[w*.03,w*.03,0,0])
      screens.rect(x+w*.425,y,w*.15,height*.031)
    }
    draw()
  }
  function tick(now){
    if(reduced.matches||!visible||document.hidden||scrollTimer!==undefined)return
    if(now-last<30){frame=requestAnimationFrame(tick);return}
    const delta=Math.min(.1,(now-last)/1000)
    snowfall+=delta
    elapsed=(elapsed+delta)%14
    last=now
    draw()
    frame=requestAnimationFrame(tick)
  }
  function sync(){
    cancelAnimationFrame(frame)
    if(!visible||document.hidden||scrollTimer!==undefined)return
    if(reduced.matches){
      elapsed=0
      draw()
      return
    }
    last=performance.now()
    frame=requestAnimationFrame(tick)
  }
  if(story) document.addEventListener('winter-art-ready',draw)
  else Promise.allSettled(Object.values(art).map(image=>image.decode())).then(draw)
  new ResizeObserver(layout).observe(layer)
  new IntersectionObserver(([entry])=>{ visible=entry.isIntersecting; sync() }).observe(layer)
  scenesToSync.push(sync)
  }
})()
