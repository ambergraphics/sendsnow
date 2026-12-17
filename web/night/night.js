(() => {
  const about = document.querySelector('#about')
  const guide = document.querySelector('dialog')
  about.addEventListener('click', () => guide.showModal())
  guide.addEventListener('click', event => {
    if (event.target !== guide) return
    const box = guide.getBoundingClientRect()
    if (event.clientX < box.left || event.clientX > box.right ||
        event.clientY < box.top || event.clientY > box.bottom) guide.close()
  })

  const canvas = document.querySelector('.scene canvas')
  const scene = canvas.parentElement
  const ctx = canvas.getContext('2d')
  const control = document.querySelector('#snow')
  const motion = matchMedia('(prefers-reduced-motion: reduce)')
  let enabled = !motion.matches
  let width, height, flakes, frame, lastTime
  const pointer = { x: -200, y: -200 }

  function resize() {
    width = canvas.clientWidth
    height = canvas.clientHeight
    const scale = Math.min(2, window.devicePixelRatio || 1)
    canvas.width = width * scale
    canvas.height = height * scale
    ctx.setTransform(scale, 0, 0, scale, 0, 0)
    flakes = Array.from({length: Math.min(260, Math.ceil(width * height / 7300))}, () => ({
      x: Math.random() * width,
      y: Math.random() * height,
      r: .45 + Math.random() ** 3 * 2.45,
      alpha: .25 + Math.random() * .6,
      phase: Math.random() * Math.PI * 2
    }))
  }

  function draw(time) {
    const dt = Math.min(.05, (time - lastTime) / 1000)
    lastTime = time
    ctx.clearRect(0, 0, width, height)
    ctx.fillStyle = '#fff'
    for (const f of flakes) {
      f.x += dt * (4 + 8 * Math.sin(time / 1600 + f.phase))
      f.y += dt * (10 + 12 * f.r)
      const dx = f.x - pointer.x
      const dy = f.y - pointer.y
      const drift = Math.max(0, 1 - (dx * dx + dy * dy) / 9500) * dt * 3
      f.x += dx * drift
      f.y += dy * drift
      if (f.y > height + 4) f.y = -4
      if (f.x > width + 4) f.x = -4
      if (f.x < -4) f.x = width + 4
      ctx.globalAlpha = f.alpha
      ctx.beginPath()
      ctx.arc(f.x, f.y, f.r, 0, Math.PI * 2)
      ctx.fill()
    }
    frame = requestAnimationFrame(draw)
  }

  function sync() {
    control.setAttribute('aria-pressed', String(enabled))
    control.title = enabled ? 'Pause snow' : 'Start snow'
    cancelAnimationFrame(frame)
    if (!enabled) ctx.clearRect(0, 0, width, height)
    if (!enabled || document.hidden || guide.open) return
    lastTime = performance.now()
    frame = requestAnimationFrame(draw)
  }

  scene.addEventListener('pointermove', event => {
    pointer.x = event.pageX
    pointer.y = event.pageY
  })
  scene.addEventListener('pointerleave', () => { pointer.x = -200 })
  control.hidden = false
  control.addEventListener('click', () => { enabled = !enabled; sync() })
  motion.addEventListener('change', () => { enabled = !motion.matches; sync() })
  document.addEventListener('visibilitychange', sync)
  about.addEventListener('click', sync)
  guide.addEventListener('close', sync)
  new ResizeObserver(resize).observe(scene)
  resize()
  sync()
})()
