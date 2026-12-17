(() => {
  const canvas = document.querySelector('canvas')
  const ctx = canvas.getContext('2d')
  const weather = document.querySelector('#weather')
  const motion = matchMedia('(prefers-reduced-motion: reduce)')
  const button = document.querySelector('#throw')
  const status = document.querySelector('[role=status]')
  const flakes = Array.from({length:135}, () => ({
    x: Math.random(), y: Math.random(), r: .8 + Math.random()*2.6
  }))
  let w,h,frame,last,flight,visible=true, snow=!motion.matches
  function resize(){
    const scale = Math.min(2,devicePixelRatio)
    w=canvas.clientWidth
    h=canvas.clientHeight
    canvas.width=w*scale
    canvas.height=h*scale
    ctx.scale(scale,scale)
  }
  new ResizeObserver(resize).observe(canvas)
  function dot(x,y,r,fill='white'){
    ctx.fillStyle=fill
    ctx.beginPath()
    ctx.arc(x,y,r,0,Math.PI*2)
    ctx.fill()
  }
  function draw(now){
    frame=null
    const dt=Math.min(.04,(now-last)/1000 || 0)
    last=now
    ctx.clearRect(0,0,w,h)
    if(snow){
      for(const f of flakes){
        f.y=(f.y+dt*(9+11*f.r)/h)%1
        ctx.globalAlpha=.35+f.r*.14
        dot(w*f.x+12*Math.sin(now*.001+f.x*12),h*f.y,f.r)
      }
      ctx.globalAlpha=1
    }
    if(flight){
      const t=(now-flight.start)/850
      const x0=w*(w<=720?.39:w<=h?.31:.22), x1=w*.84
      const y0=h*(w<=720?.85:.78), y1=h*.73
      const x=flight.back?x1:x0, y=flight.back?y1:y0
      const dx=x0+x1-2*x, dy=y0+y1-2*y
      if(t<1 && !motion.matches){
        for(let i=12;i>=0;i--){
          const p=Math.max(0,t-i*.014)
          const bx=x+dx*p, by=y+dy*p-h*.64*p*(1-p)
          const r=(12+Math.sin(p*Math.PI)*14)
          if(i){
            ctx.globalAlpha=(13-i)/15
            dot(bx,by,r*.19)
          }else{
            ctx.globalAlpha=1
            const g=ctx.createRadialGradient(bx-r*.3,by-r*.4,2,bx,by,r*1.35)
            g.addColorStop(0,'white')
            g.addColorStop(.52,'#f5fcff')
            g.addColorStop(1,'#93b7e7')
            ctx.shadowColor='#3867a56b'
            ctx.shadowBlur=10
            dot(bx,by,r,g)
            ctx.shadowBlur=0
          }
        }
      }else if(t<1.6){
        const u=Math.max(0,(t-1)/.6)
        ctx.globalAlpha=1-u
        for(let i=0;i<60;i++){
          const d=motion.matches?18:u*(30+i*1.2)
          dot(x+dx+Math.cos(i*13)*d,y+dy+Math.sin(i*13)*d+50*u*u,2+i%5)
        }
        ctx.globalAlpha=1
      }else if(!flight.back && !motion.matches){
        flight={start:now,back:true}
      }else{
        flight=null
        status.textContent='Snowball landed!'
        button.firstChild.textContent='Throw again '
      }
    }
    schedule()
  }
  function schedule(){
    if(!frame && visible && (snow||flight)) frame=requestAnimationFrame(draw)
  }
  new IntersectionObserver(([entry])=>{
    visible=entry.isIntersecting
    schedule()
  }).observe(canvas)
  function setSnow(value){
    snow=value
    weather.setAttribute('aria-pressed',String(snow))
    if(!snow) ctx.clearRect(0,0,w,h)
    schedule()
  }
  motion.addEventListener('change',()=>setSnow(!motion.matches))
  weather.onclick=()=>setSnow(!snow)
  setSnow(snow)
  button.onclick=()=>{
    flight={start:performance.now()-(motion.matches?850:0),back:false}
    status.textContent='Snowball thrown'
    schedule()
  }
})()
