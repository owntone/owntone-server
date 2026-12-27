<template>
  <div v-if="!isItem" class="py-5">
    <div class="media-content">
      <span
        :id="`index_${index}`"
        class="tag is-small has-text-weight-bold"
        v-text="index"
      />
    </div>
  </div>
  <div
    v-else
    class="media is-align-items-center mb-0"
    :class="{ 'is-clickable': isPlayable, 'is-not-allowed': !isPlayable }"
    @click="open"
  >
    <label
      v-if="isSelectable"
      class="is-tick is-clickable is-flex is-align-items-center"
      @click.stop
    >
      <input
        type="checkbox"
        :aria-label="$t('actions.select')"
        :checked="selection.has(uri)"
        @change="toggleSelection"
      />
    </label>
    <mdicon v-if="icon" class="media-left icon" :name="icon" />
    <control-image
      v-if="image"
      :url="image.url"
      :caption="image.caption"
      class="media-left is-small"
    />
    <div class="media-content">
      <div
        v-for="(line, position) in lines"
        :key="position"
        :class="{
          'is-size-6': position === 0,
          'is-size-7': position !== 0,
          'has-text-weight-bold': position !== 2,
          'has-text-grey': (position !== 0 || isRead) && isPlayable,
          'has-text-grey-light': !isPlayable
        }"
        v-text="line"
      />
      <div v-if="!isPlayable" class="is-size-7 has-text-grey">
        <slot name="reason" />
      </div>
    </div>
    <div v-if="progress" class="media-right">
      <control-progress :value="progress" />
    </div>
    <div v-if="isSelectable" class="media-right">
      <a :title="$t('actions.add')" @click.prevent.stop="addToQueue">
        <mdicon class="icon has-text-grey" name="playlist-plus" size="16" />
      </a>
    </div>
    <div class="media-right">
      <a @click.prevent.stop="openDetails">
        <mdicon class="icon has-text-grey" name="dots-vertical" size="16" />
      </a>
    </div>
  </div>
</template>

<script setup>
import { computed, inject } from 'vue'
import ControlImage from '@/components/ControlImage.vue'
import ControlProgress from '@/components/ControlProgress.vue'
import queue from '@/api/queue'

const props = defineProps({
  icon: { default: null, type: String },
  image: { default: null, type: Object },
  index: { default: null, type: [String, Number] },
  isItem: { default: true, type: Boolean },
  isPlayable: { default: true, type: Boolean },
  isRead: { default: false, type: Boolean },
  lines: { default: null, type: Array },
  progress: { default: null, type: Number },
  // Needed only to select the item or to add it to the queue
  uri: { default: '', type: String }
})

const emit = defineEmits(['open', 'openDetails'])

// Set of selected URIs, provided only by the pages supporting bulk actions
const selection = inject('selection', null)
const isSelectable = computed(() => Boolean(selection && props.uri))

const addToQueue = () => queue.addUri(props.uri)
const toggleSelection = () => {
  // The delete function returns false if the item was not selected
  if (!selection.delete(props.uri)) {
    selection.add(props.uri)
  }
}

const open = () => emit('open')
const openDetails = () => emit('openDetails')
</script>

<style scoped>
/* The clickable area is larger than the box to avoid opening the item by mistake */
.is-tick {
  align-self: stretch;
  flex-shrink: 0;
  margin-block: -0.75rem;
  padding-inline: 0.25rem 1.75rem;
}
.is-not-allowed {
  cursor: not-allowed;
}
</style>
