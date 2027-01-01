<template>
  <div class="buttons is-bulk-actions mb-0">
    <label
      v-if="selected.length || displayed.length === total"
      class="button is-small is-rounded"
    >
      <input
        type="checkbox"
        class="mr-2"
        :checked="selected.length === displayed.length"
        :indeterminate="
          selected.length > 0 && selected.length < displayed.length
        "
        @change="toggleAll"
      />
      <span v-text="label" />
    </label>
    <template v-if="showAll || selected.length">
      <control-button
        v-for="button in buttons"
        :key="button.icon"
        :button="button"
      />
    </template>
  </div>
</template>

<script setup>
import { computed, inject, ref } from 'vue'
import ControlButton from '@/components/ControlButton.vue'
import queue from '@/api/queue'
import { useI18n } from 'vue-i18n'

/*
 * Queue actions for the items of a list. They apply to the selected items or, if
 * nothing is selected, to all the items.
 *
 * The page using this component must call provideSelection(). The boxes of the
 * individual items are part of ListItem.
 */
const props = defineProps({
  // GroupedList displayed by the page
  items: { required: true, type: Object },
  /*
   * Needed only if the list may display a part of the items. Returns a promise
   * of all the items, either as { expression } or as { uris }.
   */
  resolveAll: { default: null, type: Function },
  // If false, the actions are shown only when something is selected
  showAll: { default: true, type: Boolean }
})

const { n, t } = useI18n()
const selection = inject('selection')
const isBusy = ref(false)

// Iterate over the list to get the items as displayed, i.e. sorted and filtered
const displayed = computed(() =>
  [...props.items].filter(({ isItem }) => isItem).map(({ item }) => item.uri)
)
// The selection may contain items of other lists on the same page
const selected = computed(() =>
  displayed.value.filter((uri) => selection.has(uri))
)
const total = computed(
  () => (props.resolveAll && props.items.total) || displayed.value.length
)

const clear = () => {
  selected.value.forEach((uri) => selection.delete(uri))
}

// As in most mail clients, a partial selection is cleared and not completed
const toggleAll = (event) => {
  const isSelecting = !selected.value.length
  if (isSelecting) {
    displayed.value.forEach((uri) => selection.add(uri))
  } else {
    clear()
  }
  /*
   * The browser has already checked the box when a partial selection is cleared.
   * Vue does not reset it, because the bound value was and remains false.
   */
  event.target.checked = isSelecting
}

const label = computed(
  () =>
    (selected.value.length &&
      t('selection.selected', { count: n(selected.value.length) })) ||
    t('selection.all')
)

/*
 * Calls one of the functions, depending on how the items are identified. The
 * selection is kept if the call fails, so that the user can try again.
 */
const run = async (onExpression, onUris) => {
  isBusy.value = true
  try {
    if (selected.value.length) {
      await onUris(selected.value)
      clear()
    } else {
      const { expression, uris } = (await props.resolveAll?.()) ?? {
        uris: displayed.value
      }
      await ((expression && onExpression(expression)) || onUris(uris))
    }
  } finally {
    isBusy.value = false
  }
}

const add = () =>
  run(
    (expression) => queue.addExpression(expression),
    (uris) => queue.addUris(uris)
  )

const addNext = () =>
  run(
    (expression) => queue.addExpression(expression, true),
    (uris) => queue.addUris(uris, true)
  )

const play = () =>
  run(
    (expression) => queue.playExpression(expression, false),
    (uris) => queue.playUris(uris)
  )

const buttons = computed(() =>
  [
    {
      handler: add,
      icon: 'playlist-plus',
      title:
        (selected.value.length && t('actions.add')) ||
        t('selection.add-all', { count: n(total.value) })
    },
    { handler: addNext, icon: 'playlist-play', key: 'actions.add-next' },
    { handler: play, icon: 'play', key: 'actions.play' }
  ].map((button) => ({ ...button, disabled: isBusy.value }))
)
</script>
