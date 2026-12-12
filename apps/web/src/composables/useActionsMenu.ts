import { nextTick, ref, useId } from 'vue'

/** One choice in a row's Actions menu (components/admin/ActionsMenu.vue). `to` makes it a link. */
export interface RowAction<K extends string = string> {
  key: K
  label: string
  hint: string
  danger?: boolean
  to?: string
}

/** Which row's Actions menu is open in a Control center list (one at a time), and the ids tying button to menu. */
export function useActionsMenu() {
  const uid = useId()
  const openId = ref<string | null>(null)
  const buttonId = (id: string) => `${uid}-btn-${id}`
  const menuId = (id: string) => `${uid}-menu-${id}`
  function toggle(id: string) {
    openId.value = openId.value === id ? null : id
  }
  /**
   * v-bind on the row's top part (inside an li with px-4 py-3): clicking anywhere on it toggles the
   * actions, like the button. Links, buttons and text selection keep working. Keyboard users have the
   * button. Pass enabled = false for rows without actions (recused).
   */
  function rowProps(id: string, enabled = true) {
    if (!enabled) return {}
    return {
      'data-actions-toggle': '',
      class: '-mx-4 -my-3 cursor-pointer px-4 py-3 transition-colors hover:bg-surface-2',
      onClick: (e: MouseEvent) => {
        if (e.target instanceof Element && e.target.closest('a, button')) return
        if (window.getSelection()?.toString()) return
        toggle(id)
      },
    }
  }
  function close() {
    openId.value = null
  }
  /** Closes from the keyboard: focus goes back to the row's button. */
  function closeToButton(id: string) {
    close()
    void nextTick(() => document.getElementById(buttonId(id))?.focus())
  }
  return { openId, buttonId, menuId, toggle, rowProps, close, closeToButton }
}
