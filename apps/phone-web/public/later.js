// Pages whose scripts aren't needed for the picture: they load once it's up and the phone has nothing else to do, or at
// the first tap if that comes sooner.

const SETTLE_MS = 1500;

let styles = null;
/** The stylesheet these pages share. */
function loadStyles() {
  return styles ??= new Promise((resolve, reject) => {
    const link = document.createElement('link');
    link.rel = 'stylesheet';
    link.href = '/pages.css';
    link.onload = resolve;
    link.onerror = () => {
      link.remove();
      styles = null;
      reject(new Error('No styles'));
    };
    document.head.append(link);
  });
}

/** `load` fetches the script and resolves to the page, which has an `open()`. With `ability`, the button is there only
    while the Mac can do it. */
export function createLater({ mac, toast }) {
  const pages = [];
  let planned = false;

  return {
    page(button, load, ability = null) {
      let made = null;
      const page = {
        /** The page, if its script has arrived. */
        now: null,
        get: () => made ??= Promise.all([load(), loadStyles()]).then(([result]) => page.now = result, error => {
          made = null;
          throw error;
        })
      };
      const show = async () => {
        if (!page.now) button.setAttribute('aria-busy', 'true');
        try {
          (await page.get()).open();
        } catch {
          toast('That page didn’t load. Check your connection.', 'error', show);
        }
        button.removeAttribute('aria-busy');
      };
      button.addEventListener('click', show);
      if (ability) mac.onChange(() => { button.hidden = !mac.can(ability); });
      pages.push(page);
      return page;
    },

    /** The picture is up: fetch the rest, one after another. */
    fetchAll() {
      if (planned) return;
      planned = true;
      setTimeout(async () => {
        for (const page of pages) await page.get().catch(() => { planned = false; });
      }, SETTLE_MS);
    }
  };
}
