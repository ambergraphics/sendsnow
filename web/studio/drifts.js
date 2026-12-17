(() => {
  const reduce = matchMedia('(prefers-reduced-motion: reduce)')
  const random = (lo, hi) => lo + Math.random() * (hi - lo)
  const unit = n => Math.min(1, Math.max(0, n))
  const smooth = n => unit(n) ** 2 * (3 - 2 * unit(n))

  // Paint a fresh, asymmetric ridge once, then cut pieces from the same texture.
  // Local (0,0) is the top left corner of the button.
  function bank(width, ratio) {
    const source = document.createElement('canvas')
    source.width = Math.ceil((width + 12) * ratio)
    source.height = 48 * ratio
    const c = source.getContext('2d')
    c.scale(ratio, ratio)
    c.translate(6, 24)
    const thick = Math.min(1, width / 135)
    c.scale(1, thick)
    const outline = new Path2D()
    outline.moveTo(1, 7)
    outline.bezierCurveTo(1, -3, 5, -5, 11, -5)
    const count = Math.max(4, Math.round(width / 22))
    const dx = (width - 22) / count
    for (let i = 0; i < count; i++) {
      const x = 11 + i * dx
      const peak = random(-16, -6)
      outline.quadraticCurveTo(x + dx * .38, peak, x + dx, i === count - 1 ? -5 : random(-11, -5))
    }
    outline.bezierCurveTo(width - 4, -5, width - 1, 1, width - 1, 7)
    outline.quadraticCurveTo(width - 2, 14, width - 11, 8)
    for (let i = count; i > 0; i--) {
      const x = 11 + i * dx
      outline.bezierCurveTo(x - dx * .35, random(3, 9), x - dx * .66, random(5, 15), x - dx, random(5, 8))
    }
    outline.quadraticCurveTo(2, 15, 1, 7)
    outline.closePath()
    const snow = c.createLinearGradient(0, -9, 0, 10)
    snow.addColorStop(0, '#fff')
    snow.addColorStop(.58, '#f4f9ff')
    snow.addColorStop(.88, '#d6e8fa')
    snow.addColorStop(1, '#c2d9f0')
    c.fillStyle = snow
    c.shadowColor = '#507fb344'
    c.shadowBlur = 3 * ratio
    c.shadowOffsetY = 2 * ratio
    c.fill(outline)
    c.shadowColor = 'transparent'
    c.clip(outline)
    for (let n = 0; n < width * 2; n++) {
      c.fillStyle = n % 3 ? '#ffffffbf' : '#9ebddb32'
      c.beginPath()
      c.arc(random(0, width), random(-11, 10), random(.2, 1.15), 0, 2 * Math.PI)
      c.fill()
    }
    return source
  }

  // Tilt each fracture in a different direction. The break travels out from
  // the press, then the clumps disintegrate in flight before reaching the edge.
  function fracture(width, origin) {
    const count = Math.max(6, Math.round(width / 15))
    const cuts = Array.from({length:count + 1}, (_, i) => {
      const x = width * i / count
      return [x + random(-5,5), x + random(-2,2), x + random(-5,5)]
    })
    cuts[0].fill(-6)
    cuts[count].fill(width + 6)
    return cuts.slice(1).map((right, i) => {
      const left = cuts[i]
      const x = (left[1] + right[1]) / 2
      const away = (x - origin) / width
      const shape = new Path2D()
      shape.moveTo(left[0], -22)
      shape.lineTo(left[1], 0)
      shape.lineTo(left[2], 22)
      shape.lineTo(right[2], 22)
      shape.lineTo(right[1], 0)
      shape.lineTo(right[0], -22)
      shape.closePath()
      const grains = Array.from({length:16}, (_, k) => ({
        x: random(-7, 7), y: random(-6, 5), vx: random(-70,70),
        vy: random(-110, 22), radius: k < 4 ? random(2,4.4) : random(.45,1.9)
      }))
      return {x, shape, grains, delay: Math.abs(away) * .125,
        vx: away * 86 + random(-37,37), vy: random(-106,-24),
        spin: random(-7,7), split: random(.14,.28)}
    })
  }

  function mount(button) {
    const canvas = document.createElement('canvas')
    canvas.className = 'drift'
    canvas.setAttribute('aria-hidden', 'true')
    button.append(canvas)
    const c = canvas.getContext('2d')
    let width, height, cap, frame, start, pieces
    function paint() {
      c.drawImage(cap, -6, -24, width + 12, 48)
    }
    function reset() {
      cancelAnimationFrame(frame)
      frame = 0
      canvas.classList.remove('falling')
      c.clearRect(-72, -68, width + 144, height + 122)
      paint()
    }
    function resize() {
      width = button.clientWidth
      height = button.clientHeight
      const ratio = Math.min(devicePixelRatio, 2)
      canvas.width = (width + 144) * ratio
      canvas.height = (height + 122) * ratio
      c.setTransform(ratio,0,0,ratio,72 * ratio,68 * ratio)
      cap = bank(width, ratio)
      reset()
    }
    function render(now) {
      const age = Math.max(0, (now - start) / 1000)
      if (age >= 1.68 || reduce.matches || document.hidden) return reset()
      c.clearRect(-72, -68, width + 144, height + 122)
      if (age < .97) for (const p of pieces) {
        const t = Math.max(0, age - p.delay)
        const y = p.vy * t + 550 * t * t
        const x = p.x + p.vx * t
        const broken = smooth((t - p.split) / .12)
        if (broken < 1) {
          c.save()
          c.translate(x,y)
          c.rotate(t * p.spin)
          c.scale(1 - broken, 1 - broken)
          c.translate(-p.x, 0)
          c.clip(p.shape)
          paint()
          c.restore()
        }
        // Fine snow lifts away first. Heavier grains leave the core later.
        c.save()
        for (const g of p.grains) {
          const dust = g.radius < 2
          const elapsed = dust ? t : t - p.split
          if (elapsed <= 0) continue
          const gx = x + g.x + g.vx * elapsed
          const gy = y + g.y + g.vy * elapsed - (dust ? 210 : 0) * elapsed ** 2
          const opacity = 1 - smooth((gy - height * .6) / (height * .4 + 30))
          if (!opacity) continue
          c.globalAlpha = opacity * (dust ? .85 : broken)
          c.fillStyle = '#fff'
          c.beginPath()
          c.ellipse(gx, gy, g.radius, g.radius * .84, p.spin * elapsed, 0, 2 * Math.PI)
          c.fill()
          if (!dust) {
            c.fillStyle = '#b4d2ecaa'
            c.beginPath()
            c.ellipse(gx, gy + g.radius * .6, g.radius * .75, g.radius * .3, 0, 0, 2*Math.PI)
            c.fill()
          }
        }
        c.restore()
      }
      if (age > .76) {
        const growth = smooth((age - .76) / .92)
        c.save()
        c.globalAlpha = Math.min(1, growth * 3)
        c.scale(1, growth)
        paint()
        c.restore()
      }
      frame = requestAnimationFrame(render)
    }
    button.addEventListener('click', event => {
      if (frame || !cap) return
      if (reduce.matches) {
        cap = bank(width, Math.min(devicePixelRatio,2))
        reset()
        return
      }
      const origin = event.detail ? event.clientX - button.getBoundingClientRect().left : width / 2
      pieces = fracture(width, origin)
      canvas.classList.add('falling')
      start = performance.now()
      frame = requestAnimationFrame(render)
    })
    new ResizeObserver(resize).observe(button)
    reduce.addEventListener('change', reset)
  }
  document.querySelectorAll('.logos button').forEach(mount)
})()
