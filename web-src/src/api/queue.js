import api from '@/api'
import i18n from '@/i18n'
import { useNotificationsStore } from '@/stores/notifications'
import { useQueueStore } from '@/stores/queue'

const { t } = i18n.global
const BASE_URL = './api/queue'
// URIs are sent in the query string, whose length may be limited by proxies
const URIS_PER_REQUEST = 100

const notifyAdded = (count) => {
  useNotificationsStore().add({
    text: t('server.appended-tracks', { count }),
    timeout: 2000,
    type: 'info'
  })
}

/*
 * Adds the URIs at the given position, or at the end of the queue if there is
 * none. Returns the number of tracks added. If a batch fails, the tracks of the
 * previous ones remain in the queue.
 */
const addInBatches = async (uris, position = null) => {
  let count = 0
  for (let index = 0; index < uris.length; index += URIS_PER_REQUEST) {
    const params = { uris: uris.slice(index, index + URIS_PER_REQUEST).join() }
    if (position !== null) {
      // Insert after the tracks of the previous batches
      params.position = position + count
    }
    // Batches must be added one after the other to preserve the order
    // eslint-disable-next-line no-await-in-loop
    const data = await api.post(`${BASE_URL}/items/add`, null, { params })
    count += data.count
  }
  return count
}

export default {
  async add(params, next = false) {
    if (next) {
      const { current } = useQueueStore()
      if (current?.id) {
        params.position = current.position + 1
      }
    }
    const data = await api.post(`${BASE_URL}/items/add`, null, { params })
    notifyAdded(data.count)
    return data
  },
  addExpression(expression, next = false) {
    return this.add({ expression }, next)
  },
  addUri(uris, next = false) {
    return this.add({ uris }, next)
  },
  // Same as addUri(), for a list of any length
  async addUris(uris, next = false) {
    const { current } = useQueueStore()
    const position = (next && current?.id && current.position + 1) || null
    notifyAdded(await addInBatches(uris, position))
  },
  clear() {
    return api.put(`${BASE_URL}/clear`)
  },
  move(id, position) {
    return api.put(`${BASE_URL}/items/${id}`, null, {
      params: { new_position: position }
    })
  },
  playExpression(expression, shuffle, position) {
    const params = {
      clear: 'true',
      expression,
      playback: 'start',
      playback_from_position: position,
      shuffle
    }
    return api.post(`${BASE_URL}/items/add`, null, { params })
  },
  playUri(uris, shuffle, position) {
    const params = {
      clear: 'true',
      playback: 'start',
      playback_from_position: position,
      shuffle,
      uris
    }
    return api.post(`${BASE_URL}/items/add`, null, { params })
  },
  // Playback starts with the first batch, without waiting for the others
  async playUris(uris) {
    await this.playUri(uris.slice(0, URIS_PER_REQUEST).join(), false)
    await addInBatches(uris.slice(URIS_PER_REQUEST))
  },
  remove(id) {
    return api.delete(`${BASE_URL}/items/${id}`)
  },
  async saveToPlaylist(name) {
    const { data } = await api.post(`${BASE_URL}/save`, null, {
      params: { name }
    })
    useNotificationsStore().add({
      text: t('server.queue-saved', { name }),
      timeout: 2000,
      type: 'info'
    })
    return data
  },
  state() {
    return api.get(BASE_URL)
  }
}
