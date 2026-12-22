/**
 * Discord sends avatars at 128px unless asked for more, which is blurry when drawn big. Returns the
 * same picture at `size` pixels (WebP, a fraction of the PNG's weight); other URLs come back as is.
 */
export function largeAvatar(url: string, size: 256 | 512 | 1024 = 512): string {
  const m = /^(https:\/\/cdn\.discordapp\.com\/avatars\/[^?#]+)\.(png|jpe?g|webp|gif)(?:[?#].*)?$/i.exec(url)
  if (!m) return url
  const ext = m[2]?.toLowerCase() === 'gif' ? 'gif' : 'webp'
  return `${m[1]}.${ext}?size=${size}`
}
