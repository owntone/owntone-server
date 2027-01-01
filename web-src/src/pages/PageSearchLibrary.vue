<template>
  <content-with-search
    :components="components"
    :expanded="expanded"
    :get-items="getItems"
    :history="history"
    :results="results"
    @search="newSearch"
    @search-library="newSearch"
    @search-query="openSearch"
    @search-spotify="searchSpotify"
    @expand="expand"
  >
    <template #actions="{ items, type }">
      <control-bulk-actions
        v-if="type !== 'composer'"
        :items="items"
        :resolve-all="() => resolveAll(type)"
      />
    </template>
    <template #help>
      <i18n-t
        tag="p"
        class="help has-text-centered"
        keypath="page.search.help"
        scope="global"
      >
        <template #query>
          <code>query:</code>
        </template>
        <template #help>
          <a
            href="https://owntone.github.io/owntone-server/smart-playlists/"
            target="_blank"
            v-text="$t('page.search.expression')"
          />
        </template>
      </i18n-t>
    </template>
  </content-with-search>
</template>

<script setup>
import { computed, onMounted, ref } from 'vue'
import { provideSelection, useBackState } from '@/lib/Selection'
import ContentWithSearch from '@/templates/ContentWithSearch.vue'
import ControlBulkActions from '@/components/ControlBulkActions.vue'
import { GroupedList } from '@/lib/GroupedList'
import ListAlbums from '@/components/ListAlbums.vue'
import ListArtists from '@/components/ListArtists.vue'
import ListComposers from '@/components/ListComposers.vue'
import ListPlaylists from '@/components/ListPlaylists.vue'
import ListTracks from '@/components/ListTracks.vue'
import library from '@/api/library'
import { useRouter } from 'vue-router'
import { useSearchStore } from '@/stores/search'

const PAGE_SIZE = 3
const SEARCH_TYPES = [
  'track',
  'artist',
  'album',
  'composer',
  'playlist',
  'audiobook',
  'podcast'
]

const router = useRouter()
const searchStore = useSearchStore()

// Composers have no URI, thus no bulk actions
const components = {
  album: ListAlbums,
  artist: ListArtists,
  audiobook: ListAlbums,
  composer: ListComposers,
  playlist: ListPlaylists,
  podcast: ListAlbums,
  track: ListTracks
}

const limit = ref(PAGE_SIZE)
/*
 * Query of the displayed results. The one in the store is bound to the input
 * field, so it may have been edited since the last search.
 */
const query = ref('')
const results = ref(new Map())
const types = ref(SEARCH_TYPES)

const selection = provideSelection()
// Type whose results are all displayed, restored when coming back to the page
const expandedType = useBackState('expanded', () => ref(null))

const expanded = computed(() => types.value.length === 1)

const history = computed(() => searchStore.history)

const getItems = (items) => items

const reset = () => {
  results.value.clear()
  types.value.forEach((type) => {
    results.value.set(type, new GroupedList())
  })
}

const getParameters = (type) => {
  const music = type !== 'audiobook' && type !== 'podcast'
  const kind = (music && 'music') || type
  const parameters = { type: (music && type) || 'album' }
  if (query.value.startsWith('query:')) {
    parameters.expression = `(${query.value.replace(/^query:/u, '').trim()}) and media_kind is ${kind}`
  } else if (music) {
    parameters.query = query.value
    parameters.media_kind = kind
  } else {
    parameters.expression = `(album includes "${query.value}" or artist includes "${query.value}") and media_kind is ${kind}`
  }
  return parameters
}

const fetchItems = async (type, limitArg) => {
  const parameters = { ...getParameters(type), limit: limitArg }
  const data = await library.search(parameters)
  return data[`${parameters.type}s`]
}

const searchItems = async (type) => {
  results.value.set(type, new GroupedList(await fetchItems(type, limit.value)))
}

/*
 * Returns all the results of the given type, even those not displayed. Tracks use
 * the expression when there is one, because adding them one by one is far slower.
 * This is not possible for the other types: it would add the matching tracks only
 * instead of the whole albums.
 */
const resolveAll = async (type) => {
  const { expression } = getParameters(type)
  if (type === 'track' && expression) {
    return { expression }
  }
  const { items } =
    (expanded.value && results.value.get(type)) || (await fetchItems(type, -1))
  return { uris: items.map((item) => item.uri) }
}

const search = (typesArg = SEARCH_TYPES, limitArg = PAGE_SIZE) => {
  if (searchStore.query) {
    types.value = typesArg
    limit.value = limitArg
    searchStore.query = searchStore.query.trim()
    query.value = searchStore.query
    reset()
    types.value.forEach((type) => {
      searchItems(type)
    })
    searchStore.add(searchStore.query)
  }
}

const newSearch = () => {
  selection.clear()
  expandedType.value = null
  search()
}

const openSearch = (newQuery) => {
  searchStore.query = newQuery
  newSearch()
}

const expand = (type) => {
  expandedType.value = type
  search([type], -1)
}

const searchSpotify = () => {
  router.push({ name: 'search-spotify' })
}

onMounted(() => {
  if (expandedType.value) {
    expand(expandedType.value)
  } else {
    search()
  }
})
</script>
