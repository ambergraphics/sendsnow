(() => {
  const logo=document.querySelector('.brand img')
  function fallback(){logo.src='icon.png'}
  if(logo.complete && !logo.naturalWidth) fallback()
  else logo.addEventListener('error',fallback,{once:true})

  const reduce = matchMedia('(prefers-reduced-motion: reduce)')
  const platform=document.querySelector('#platform')
  for(const link of document.querySelectorAll('a[href="#downloads"]')){
    link.addEventListener('click',event=>{
      if(!platform.showModal || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey)return
      event.preventDefault()
      platform.showModal()
    })
  }
  platform.addEventListener('click',event=>{
    if(event.target.closest('a'))platform.close()
    if(event.target!==platform)return
    const box=platform.getBoundingClientRect()
    if(event.clientX<box.left || event.clientX>box.right ||
       event.clientY<box.top || event.clientY>box.bottom)platform.close()
  })

  const sceneAnimations=document.querySelectorAll('.solo,.pricing-together')
  const sceneObserver=new IntersectionObserver(entries=>{
    for (const entry of entries) entry.target.classList.toggle('playing',entry.isIntersecting)
  })
  sceneAnimations.forEach(scene=>sceneObserver.observe(scene))
  function pauseSceneAnimations(){
    sceneAnimations.forEach(scene=>scene.classList.toggle('paused',scrolling || document.hidden))
  }

  const backTop = document.querySelector('.back-top')
  new IntersectionObserver(([entry])=>{
    backTop.classList.toggle('visible',entry.isIntersecting)
  }).observe(document.querySelector('.credits'))

  const bar = document.querySelector('header')
  function openAnswer(){
    const target = document.getElementById(location.hash.slice(1))
    if(target instanceof HTMLDetailsElement) target.open = true
  }
  window.addEventListener('hashchange',openAnswer)
  document.querySelectorAll('a[href="#privacy"],a[href="#install"]').forEach(link=>{
    link.addEventListener('click',()=>{ document.querySelector(link.hash).open=true })
  })
  openAnswer()

  // Observe one line near the lower edge of the bar. Anchored sections start
  // 65px below the viewport top, so they also determine the tint after a jump.
  const sections=new Map(['.hero','#snowfall','#mac','.lakeside','#how','#story','#pet','#evening','#tree','#pricing','#faq','.postcard','.directory','.credits']
    .map(selector=>[document.querySelector(selector),selector.slice(1)]))
  let headerObserver
  function watchHeader(){
    headerObserver?.disconnect()
    const active=new Set()
    const line=Math.min(66,innerHeight-1)
    headerObserver=new IntersectionObserver(entries=>{
      for(const entry of entries){
        if(entry.isIntersecting) active.add(entry.target)
        else active.delete(entry.target)
      }
      const section=active.values().next().value
      if(section) bar.dataset.scene=sections.get(section)
    },{rootMargin:'-'+line+'px 0px -'+(innerHeight-line-1)+'px 0px'})
    for(const section of sections.keys()) if(section) headerObserver.observe(section)
  }
  watchHeader()
  window.addEventListener('resize',watchHeader)

  // Keep tiny transform-only layers; scroll and reduced motion freeze them in place.
  const snow=document.createElement('div')
  snow.className='site-snow'
  snow.setAttribute('aria-hidden','true')
  document.body.append(snow)
  const motion=[]
  const compact=matchMedia('(max-width: 640px)')
  let scrolling=false
  function syncSnow(){
    const freeze=scrolling || reduce.matches || document.hidden
    for(const animation of motion){
      if(freeze) animation.pause()
      else animation.play()
    }
  }

  function buildSnow(){
    for(const animation of motion) animation.cancel()
    motion.length=0
    snow.replaceChildren()
    const count=compact.matches?26:48
    for(let i=0;i<count;i++){
      const depth=Math.random()
      const x=(i+Math.random())/count
      const outer=x<.24 || x>.76
      const crystal=outer && i%5===1
      const size=crystal?12+depth*4:1.6+depth*(outer?3.7:2.5)
      const drift=(i%2?1:-1)*(10+depth*24)
      let dot
      if(crystal){
        dot=document.createElementNS('http://www.w3.org/2000/svg','svg')
        dot.setAttribute('viewBox','-13 -13 26 26')
        const arms=Array.from({length:6},(_,j)=>'<path d="M0 0V-11M-3.5-9 0-5.5 3.5-9" transform="rotate('+60*j+')"/>').join('')
        dot.innerHTML='<g stroke="#7296bd77" stroke-width="3.5">'+arms+'</g><g stroke="white" stroke-width="2">'+arms+'</g>'
      }else dot=document.createElement('i')
      dot.style.cssText='left:'+x*100+'%;width:'+size+'px;height:'+size+'px;opacity:'+(.52+depth*.38)
      snow.append(dot)
      const duration=22000-depth*12500
      const frames=[0,.25,.5,.75,1].map((p,j)=>{
        const sway=[0,1,.25,-.6,.25][j]*drift
        return {transform:'translate('+sway+'px,calc('+p*100+'vh + '+(p*36-18)+'px)) rotate('+(crystal?180*p:0)+'deg)'}
      })
      // Stagger the initial positions even when motion starts disabled.
      motion.push(dot.animate(frames,{duration,delay:-duration*((i*.618034+Math.random()*.22)%1),iterations:Infinity}))
    }
    syncSnow()
  }
  buildSnow()
  compact.addEventListener('change',buildSnow)
  document.addEventListener('snow-scroll',event=>{
    scrolling=event.detail
    syncSnow()
    pauseSceneAnimations()
  })
  document.addEventListener('visibilitychange',()=>{
    syncSnow()
    pauseSceneAnimations()
  })
  reduce.addEventListener('change',syncSnow)
})()
