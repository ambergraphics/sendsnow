(() => {
  if (new URLSearchParams(location.search).has('clean')) return
  const base = document.currentScript.src
  const host = document.createElement('aside')
  const root = host.attachShadow({mode:'open'})
  root.innerHTML = `<style>
  nav{position:fixed;bottom:calc(16px + env(safe-area-inset-bottom));left:50%;transform:translateX(-50%);z-index:1000;display:flex;gap:6px;padding:7px;border-radius:20px;background:#ffffffc9;backdrop-filter:blur(16px);box-shadow:0 3px 22px #12204630,inset 0 0 0 1px #fff9}
  a{display:block;width:52px;height:38px;border-radius:13px;background-size:cover;background-position:center;transition:transform .18s ease;box-shadow:inset 0 0 0 1px #0001}
  a[aria-current]{outline:2px solid #264572;outline-offset:1px}
  @media(hover:hover){a:hover{transform:translateY(-4px) scale(1.06)}}
  @media(max-width:600px){a{width:44px;height:34px}}
  </style><nav aria-label="Landing page concepts"></nav>`
  for(const [name,img,path] of [['Valley','valley',''],['Northern lights','aurora','night/'],['With love','mitten','studio/']]){
    const a=document.createElement('a')
    a.title=name
    a.setAttribute('aria-label',name)
    a.href=new URL(path ? path+'index.html' : 'valley.html',base)
    if(location.pathname===a.pathname || (path && location.pathname===new URL(path,base).pathname)) a.setAttribute('aria-current','page')
    a.style.backgroundImage='url("'+new URL(img+'.webp',base)+'")'
    root.querySelector('nav').append(a)
  }
  document.body.append(host)
})()
