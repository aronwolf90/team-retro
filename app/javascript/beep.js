export function beep(...frequencies) {
  try {
    const ctx = new (window.AudioContext || window.webkitAudioContext)()
    frequencies.forEach((frequency, index) => {
      const start = ctx.currentTime + index * 0.2
      const oscillator = ctx.createOscillator()
      const gain = ctx.createGain()
      oscillator.connect(gain)
      gain.connect(ctx.destination)
      oscillator.frequency.value = frequency
      gain.gain.setValueAtTime(0.2, start)
      gain.gain.exponentialRampToValueAtTime(0.0001, start + 0.8)
      oscillator.start(start)
      oscillator.stop(start + 0.8)
    })
  } catch (_) {}
}
