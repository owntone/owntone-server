// Stop waiting if the page has become shorter than it was
const TIMEOUT_MS = 2000

/*
 * Resolves with the given scroll position once the page is long enough to be
 * scrolled to it. The items are loaded after the page is displayed, so scrolling
 * immediately would leave the user at the top.
 */
export const waitForContent = (position) =>
  new Promise((resolve) => {
    const end = Date.now() + TIMEOUT_MS
    const check = () => {
      const { clientHeight, scrollHeight } = document.documentElement
      if (scrollHeight - clientHeight >= position.top || Date.now() > end) {
        resolve(position)
      } else {
        setTimeout(check, 50)
      }
    }
    setTimeout(check, 0)
  })
