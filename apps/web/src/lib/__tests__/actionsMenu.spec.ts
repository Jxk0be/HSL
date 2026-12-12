import { mount } from '@vue/test-utils'
import { defineComponent, nextTick } from 'vue'
import { describe, expect, it } from 'vitest'
import ActionsButton from '@/components/admin/ActionsButton.vue'
import ActionsMenu from '@/components/admin/ActionsMenu.vue'
import { useActionsMenu } from '@/composables/useActionsMenu'

const List = defineComponent({
  components: { ActionsButton, ActionsMenu },
  setup() {
    const menu = useActionsMenu()
    return { menu, openId: menu.openId, actions: [{ key: 'edit', label: 'Edit', hint: 'Change it' }] }
  },
  template: `<ul><li v-for="id in ['a', 'b', 'x']" :key="id">
    <div :id="'row-' + id" v-bind="menu.rowProps(id, id !== 'x')">
      <span>Name</span><a href="#">Link</a>
      <ActionsButton :id="menu.buttonId(id)" :menu-id="menu.menuId(id)" :open="openId === id" :subject="id" @toggle="menu.toggle(id)" />
    </div>
    <ActionsMenu v-if="openId === id" :id="menu.menuId(id)" :subject="id" :actions="actions" @close="menu.close" @escape="menu.closeToButton(id)" />
  </li></ul>`,
})

describe('row actions menu', () => {
  it('opens from the row or the button, one row at a time', async () => {
    const w = mount(List, { attachTo: document.body })
    const open = () => w.findAll('[role="menu"]').map((m) => m.attributes('aria-label'))
    const click = async (sel: string) => {
      // Full pointer sequence, so the menu's click-outside handling runs too.
      await w.find(sel).trigger('pointerdown')
      await w.find(sel).trigger('click')
      await nextTick()
    }
    await click('#row-a span')
    expect(open()).toEqual(['Actions for a'])
    expect(document.activeElement?.getAttribute('role')).toBe('menuitem')
    await click('#row-b span')
    expect(open()).toEqual(['Actions for b'])
    await click('#row-b span')
    expect(open()).toEqual([])
    await click('#row-a button')
    expect(open()).toEqual(['Actions for a'])
    await click('#row-a button')
    expect(open()).toEqual([])
    await click('#row-a a')
    expect(open()).toEqual([])
    await click('#row-x span') // recused row
    expect(open()).toEqual([])
    await click('#row-a span')
    await w.find('[role="menu"]').trigger('keydown', { key: 'Escape' })
    await nextTick()
    expect(open()).toEqual([])
    expect(document.activeElement?.textContent).toContain('Actions')
    w.unmount()
  })
})
