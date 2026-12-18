<template>
  <tabs-music />
  <section class="section carousel-section">
    <div class="container">
      <div class="carousel-heading">
        <div>
          <pane-title :content="{ title: $t('page.album-carousel.title') }" />
          <div class="is-size-7 is-uppercase" v-text="$t('data.albums', { count: $n(albums.length) }, albums.length)" />
        </div>
        <div class="field has-addons is-align-items-center">
          <label class="label mr-2" for="album-carousel-sort" v-text="$t('options.sort.title')" />
          <div class="control select">
            <select id="album-carousel-sort" v-model="sortBy">
              <option v-for="option in sortOptions" :key="option.value" :value="option.value" v-text="$t(`page.album-carousel.sort.${option.value}`)" />
            </select>
          </div>
          <button class="button ml-2" :disabled="!albums.length" :aria-label="$t('page.album-carousel.previous')" @click="move(-1)">
            <mdicon name="chevron-left" />
          </button>
          <button class="button" :disabled="!albums.length" :aria-label="$t('page.album-carousel.next')" @click="move(1)">
            <mdicon name="chevron-right" />
          </button>
        </div>
      </div>
      <nav
        v-if="(sortBy === 'artist' || sortBy === 'title' || sortBy === 'genre' || sortBy === 'composer' || sortBy === 'year') && (sortBy === 'artist' || sortBy === 'title' || sortBy === 'year' || metadataLoaded)"
        class="shortcut-list"
        :aria-label="$t(`page.album-carousel.sort.${sortBy}`)"
      >
        <button
          v-for="shortcut in shortcuts"
          :key="shortcut.value"
          class="button is-small is-rounded"
          @click="jumpTo(shortcut)"
          v-text="shortcut.label"
        />
      </nav>
      <div v-if="metadataLoading" class="has-text-centered my-4" v-text="$t('page.album-carousel.loading')" />
      <div v-if="sortBy !== 'composer' || metadataLoaded" ref="carousel" class="album-carousel" tabindex="0" @keydown.left.prevent="move(-1)" @keydown.right.prevent="move(1)">
        <button
          v-for="album in albums"
          :key="album.id"
          class="album-card"
          :data-album-id="album.id"
          :aria-label="`${album.name} — ${album.artist}`"
          @click="openAlbum(album)"
        >
          <img class="album-cover" :src="album.artwork_url" :alt="`${album.name} cover`" loading="lazy" />
          <span class="album-name" v-text="album.name" />
          <span class="album-details" v-text="[album.artist, album.year, album.genre, album.composer].filter(Boolean).join(' · ')" />
        </button>
      </div>
      <div v-if="(!albums.length && !metadataLoading) || (sortBy === 'composer' && metadataLoaded && !albums.length)" class="has-text-centered mt-6" v-text="$t('page.album-carousel.empty')" />
    </div>
  </section>
</template>

<script setup>
import { computed, nextTick, onMounted, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { useI18n } from 'vue-i18n'
import TabsMusic from '@/components/TabsMusic.vue'
import PaneTitle from '@/components/PaneTitle.vue'
import library from '@/api/library'

const router = useRouter()
const { t } = useI18n()
const carousel = ref(null)
const albumsData = ref([])
const sortBy = ref('artist')
const metadataLoaded = ref(false)
const metadataLoading = ref(false)
const SHORTCUT_MINIMUM = 5
const POSITION_KEY = 'owntone-album-carousel-position'
const savedPosition = (() => {
  try {
    const position = JSON.parse(sessionStorage.getItem(POSITION_KEY) || 'null')
    sessionStorage.removeItem(POSITION_KEY)
    return position
  } catch {
    return null
  }
})()

if (savedPosition?.sortBy) sortBy.value = savedPosition.sortBy

const sortOptions = computed(() => [
  { value: 'artist' },
  { value: 'genre' },
  { value: 'composer' },
  { value: 'added' },
  { value: 'year' },
  { value: 'title' },
  { value: 'played' }
])

const albumsForSort = computed(() =>
  sortBy.value === 'composer'
    ? albumsData.value.filter((album) => album.isClassical)
    : albumsData.value
)

const albums = computed(() => [...albumsForSort.value].sort((a, b) => {
  if (sortBy.value === 'year') return (b.year || 0) - (a.year || 0) || a.name.localeCompare(b.name)
  if (sortBy.value === 'added') return (Date.parse(b.time_added) || 0) - (Date.parse(a.time_added) || 0)
  if (sortBy.value === 'played') return (Date.parse(b.time_played) || 0) - (Date.parse(a.time_played) || 0)
  if (sortBy.value === 'title') return a.name.localeCompare(b.name)
  const field = sortBy.value === 'genre' || sortBy.value === 'composer' ? sortBy.value : 'artist'
  if (field === 'genre' || field === 'composer') {
    const counts = categoryCounts.value
    const groupA = counts.get(a[field]) >= SHORTCUT_MINIMUM ? a[field] : '\uffff'
    const groupB = counts.get(b[field]) >= SHORTCUT_MINIMUM ? b[field] : '\uffff'
    const groupComparison = groupA.localeCompare(groupB)
    if (groupComparison) return groupComparison
  }
  if (field === 'genre') {
    const genreComparison = (a.genre || '').localeCompare(b.genre || '')
    if (genreComparison) return genreComparison
    const artistComparison = (a.artist || '').localeCompare(b.artist || '')
    if (artistComparison) return artistComparison
    return (b.year || 0) - (a.year || 0) || a.name.localeCompare(b.name)
  }
  return (a[field] || '').localeCompare(b[field] || '') || a.name.localeCompare(b.name)
}))

const categoryCounts = computed(() => {
  const field = sortBy.value
  const counts = new Map()
  if (field === 'genre' || field === 'composer') {
    for (const album of albumsForSort.value) {
      if (album[field]) counts.set(album[field], (counts.get(album[field]) || 0) + 1)
    }
  }
  return counts
})

const shortcuts = computed(() => {
  const field = sortBy.value
  if (field === 'artist' || field === 'title') {
    const initials = new Set(albums.value.map((album) =>
      field === 'artist' ? artistInitial(album.artist) : artistInitial(album.name)
    ))
    return [...initials].sort((a, b) => a.localeCompare(b)).map((value) => ({ label: value, value, kind: `${field}-initial` }))
  }
  if (field === 'year') {
    const years = new Set(albums.value.filter((album) => album.year).map((album) => Math.floor(album.year / 5) * 5))
    return [...years].sort((a, b) => b - a).map((value) => ({ label: String(value), value, kind: 'year' }))
  }
  const popular = [...categoryCounts.value.entries()]
    .filter(([, count]) => count >= SHORTCUT_MINIMUM)
    .map(([value]) => ({ label: value, value, kind: 'category' }))
    .sort((a, b) => a.label.localeCompare(b.label))
  if (albumsForSort.value.some((album) => !album[field] || categoryCounts.value.get(album[field]) < SHORTCUT_MINIMUM)) {
    popular.push({ label: t('page.album-carousel.rest'), value: '__rest__', kind: 'rest' })
  }
  return popular
})

const artistInitial = (artist = '') => {
  const first = artist.trim().charAt(0)
  if (/\p{Letter}/u.test(first)) return first.toLocaleUpperCase()
  if (/\p{Number}/u.test(first)) return '#'
  return '\u2318'
}

const move = (direction) => {
  const firstCard = carousel.value?.querySelector('.album-card')
  if (firstCard) carousel.value.scrollBy({ left: direction * (firstCard.clientWidth + 20) * 3, behavior: 'smooth' })
}

const openAlbum = (album) => {
  sessionStorage.setItem(POSITION_KEY, JSON.stringify({
    scrollLeft: carousel.value?.scrollLeft || 0,
    sortBy: sortBy.value
  }))
  return router.push({ name: 'music-album', params: { id: album.id } })
}

const jumpTo = (shortcut) => {
  const field = sortBy.value
  const album = albums.value.find((item) => {
    if (shortcut.kind === 'artist-initial') return artistInitial(item.artist) === shortcut.value
    if (shortcut.kind === 'title-initial') return artistInitial(item.name) === shortcut.value
    if (shortcut.kind === 'year') return item.year && Math.floor(item.year / 5) * 5 === shortcut.value
    if (shortcut.kind === 'category') return item[field] === shortcut.value
    return !item[field] || categoryCounts.value.get(item[field]) < SHORTCUT_MINIMUM
  })
  if (album) {
    [...(carousel.value?.querySelectorAll('.album-card') || [])]
      .find((card) => card.dataset.albumId === String(album.id))
      ?.scrollIntoView({ behavior: 'smooth', block: 'nearest', inline: 'start' })
  }
}

const resetCarousel = () => {
  const element = carousel.value
  if (!element) return
  element.style.scrollBehavior = 'auto'
  element.scrollLeft = 0
  requestAnimationFrame(() => {
    if (carousel.value === element) element.style.removeProperty('scroll-behavior')
  })
}

const loadMetadata = async () => {
  if (metadataLoaded.value || metadataLoading.value) return
  metadataLoading.value = true
  try {
    const { tracks } = await library.search({
      expression: 'media_kind is music',
      limit: -1,
      type: 'track'
    })
    const valuesByAlbum = new Map()
    for (const track of tracks.items || []) {
      const metadata = valuesByAlbum.get(track.album_id) || { genre: new Map(), composer: new Map(), isClassical: false }
      if (track.genre?.toLocaleLowerCase().includes('classical')) metadata.isClassical = true
      for (const field of ['genre', 'composer']) {
        if (track[field]) metadata[field].set(track[field], (metadata[field].get(track[field]) || 0) + 1)
      }
      valuesByAlbum.set(track.album_id, metadata)
    }
    albumsData.value = albumsData.value.map((album) => {
      const metadata = valuesByAlbum.get(album.id)
      const primaryValue = (values) => [...(values || [])].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0]?.[0] || ''
      return {
        ...album,
        genre: primaryValue(metadata?.genre),
        composer: primaryValue(metadata?.composer),
        isClassical: metadata?.isClassical || false
      }
    })
    metadataLoaded.value = true
  } finally {
    metadataLoading.value = false
  }
}

watch(sortBy, async (value) => {
  const needsMetadata = value === 'genre' || value === 'composer'
  const metadataPromise = needsMetadata ? loadMetadata() : null
  await nextTick()
  resetCarousel()
  if (metadataPromise) {
    await metadataPromise
    await nextTick()
    resetCarousel()
  }
})

onMounted(async () => {
  const response = await library.albums('music')
  albumsData.value = response.items || []
  if (sortBy.value === 'genre' || sortBy.value === 'composer') await loadMetadata()
  if (savedPosition) {
    await nextTick()
    if (carousel.value) carousel.value.scrollLeft = savedPosition.scrollLeft || 0
  }
})
</script>

<style scoped>
.carousel-heading {
  align-items: center;
  display: flex;
  flex-wrap: wrap;
  gap: 1rem;
  justify-content: space-between;
  margin-bottom: 1.5rem;
}

.album-carousel {
  display: flex;
  gap: 1.25rem;
  overflow-x: auto;
  overscroll-behavior-x: contain;
  padding: 1rem 0 1.5rem;
  scroll-behavior: smooth;
  scroll-snap-type: x mandatory;
  scrollbar-width: thin;
}

.shortcut-list {
  display: flex;
  flex-wrap: wrap;
  gap: 0.5rem;
  margin-bottom: 0.5rem;
}

.album-card {
  background: transparent;
  border: 0;
  color: inherit;
  cursor: pointer;
  display: flex;
  flex: 0 0 clamp(18rem, 36vw, 28rem);
  flex-direction: column;
  gap: 0.35rem;
  min-width: 0;
  padding: 0;
  scroll-snap-align: start;
  text-align: left;
}

.album-cover {
  aspect-ratio: 1;
  border-radius: var(--bulma-radius-large);
  box-shadow: 0 0.5rem 1.5rem #0004;
  object-fit: cover;
  transition: transform 160ms ease;
  width: 100%;
}

.album-card:hover .album-cover,
.album-card:focus-visible .album-cover {
  transform: translateY(-0.25rem) scale(1.015);
}

.album-name,
.album-details {
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
}

.album-name { font-weight: 600; }
.album-details { font-size: 0.8rem; opacity: 0.72; }

@media (max-width: 768px) {
  .carousel-heading { align-items: flex-start; flex-direction: column; }
  .album-card { flex-basis: min(68vw, 17rem); }
}
</style>
