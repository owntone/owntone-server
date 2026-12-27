import { provide, reactive } from 'vue'

// Kept in memory only, i.e. lost when the page is reloaded
const states = new Map()

/*
 * Returns a state that survives leaving the page and coming back to it with the
 * browser's back button. Opening the page anew resets the state, so that a
 * forgotten selection does not reappear later.
 *
 * The name distinguishes the states of a same page, and create() returns the
 * initial value. Must be called during the setup of the page.
 */
export const useBackState = (name, create) => {
  const [path] = window.location.hash.slice(1).split(/[?#]/u)
  const key = `${name}:${path}`
  /*
   * Vue Router stores the next location in the history entry of a page when
   * leaving it. Hence, "forward" is set only when coming back to the page.
   */
  if (!window.history.state?.forward || !states.has(key)) {
    states.set(key, create())
  }
  return states.get(key)
}

/*
 * Enables the selection of the list items displayed by the calling component.
 * The selection contains the URIs of the selected items.
 *
 * ListItem and ControlBulkActions inject it. Without it, ListItem displays
 * neither the box nor the button to add the item to the queue.
 */
export const provideSelection = () => {
  const selection = useBackState('selection', () => reactive(new Set()))
  provide('selection', selection)
  return selection
}
