/**
 * Copy text to the clipboard. Uses the Clipboard API, falling back to a hidden textarea and
 * execCommand('copy') where the API is missing or refused (older browsers, some embedded views).
 * Returns whether it worked. Call it from a click handler.
 */
export async function copyText(text: string): Promise<boolean> {
  try {
    await navigator.clipboard.writeText(text)
    return true
  } catch {
    // Fall through to the old way.
  }
  try {
    const area = document.createElement('textarea')
    area.value = text
    area.setAttribute('readonly', '')
    area.style.position = 'fixed'
    area.style.opacity = '0'
    document.body.appendChild(area)
    area.select()
    const ok = document.execCommand('copy')
    area.remove()
    return ok
  } catch {
    return false
  }
}
