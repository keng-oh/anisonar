// アニメ・シリーズのページの下に出すプレーヤー。曲の行（animes/_song_row）の再生ボタンで選んだ曲を流す
//
// 再生ボタンは Spotify へのリンクなので、普通のクリックだけを受け取る。
// 新しいタブで開く操作（Ctrl / Cmd / Shift を押しながら、中ボタン）はブラウザに任せる
import EmbedPlayer from "./spotify_player"

export default function songPlayer() {
  // プレーヤーは Alpine のリアクティブな状態に入れない（外部の iframe を持つので Proxy で包ませない）
  let player = null
  let current = null

  const mark = (link) => {
    current?.removeAttribute("aria-current")
    link?.setAttribute("aria-current", "true")
    current = link
  }

  return {
    open: false,
    spotifyUrl: "",

    onClick(event) {
      const link = event.target.closest("[data-play-track]")
      if (!link || event.defaultPrevented || event.button !== 0) return
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return

      event.preventDefault()
      this.play(link)
    },

    play(link) {
      const trackId = link.dataset.playTrack
      const playing = player?.trackId === trackId && player.isPlaying
      mark(link)
      this.spotifyUrl = link.href
      this.open = true
      // 固定したプレーヤーがページの最後を隠さないよう、その高さだけ余白を足す
      this.$nextTick(() => {
        if (this.open) document.body.style.paddingBottom = `${this.$refs.bar.offsetHeight}px`
      })
      if (playing) return

      player ||= new EmbedPlayer(this.$refs.playerSlot)
      player.load(trackId, { play: true })
    },

    close() {
      if (!this.open) return

      const link = current
      this.reset()
      link?.focus({ preventScroll: true })
    },

    reset() {
      player?.destroy()
      player = null
      mark(null)
      this.$refs.playerSlot.replaceChildren()
      document.body.style.paddingBottom = ""
      this.open = false
    },

    destroy() {
      player?.destroy()
      player = null
    },
  }
}
