// Optional Face ID (or Touch ID, or the phone's passcode) before this phone connects to its Mac.
// It uses a passkey kept by this phone, so someone holding the unlocked phone still can't connect.
// The check happens on the phone: it guards against a person picking up the phone, not against its owner.

const STORAGE_KEY = 'lock-credential';
/** After this long in the background, the app asks again. */
const RELOCK_MS = 5 * 60 * 1000;

const random = length => crypto.getRandomValues(new Uint8Array(length));
const toBase64 = bytes => btoa(String.fromCharCode(...new Uint8Array(bytes)));
const fromBase64 = text => Uint8Array.from(atob(text), character => character.charCodeAt(0));

export function createLock({ button, toast }) {
  let credential = localStorage.getItem(STORAGE_KEY);
  let unlocked = false;
  let hiddenAt = null;
  let asking = null;
  const supported = !!(window.PublicKeyCredential && navigator.credentials?.create);

  function render() {
    button.closest('label').hidden = !supported;
    document.querySelector('#lock-note').hidden = !supported;
    button.checked = !!credential;
  }

  async function verify() {
    try {
      await navigator.credentials.get({
        publicKey: {
          challenge: random(32),
          rpId: location.hostname,
          allowCredentials: [{ type: 'public-key', id: fromBase64(credential) }],
          userVerification: 'required',
          timeout: 60000
        }
      });
      return true;
    } catch (error) {
      if (error.name !== 'NotAllowedError') toast(`Face ID didn't work: ${error.message}`, 'error');
      return false;
    }
  }

  async function turnOn() {
    try {
      const created = await navigator.credentials.create({
        publicKey: {
          rp: { name: 'MacRemote', id: location.hostname },
          user: { id: random(16), name: 'MacRemote on this phone', displayName: 'MacRemote' },
          challenge: random(32),
          pubKeyCredParams: [{ type: 'public-key', alg: -7 }, { type: 'public-key', alg: -257 }],
          authenticatorSelection: { authenticatorAttachment: 'platform', userVerification: 'required', residentKey: 'discouraged' },
          timeout: 60000
        }
      });
      credential = toBase64(created.rawId);
      localStorage.setItem(STORAGE_KEY, credential);
      unlocked = true;
      toast('Face ID is now needed to connect');
    } catch (error) {
      // Cancelled, or the phone has no passcode or passkey storage: the browser doesn't say which.
      toast(error.name === 'NotAllowedError'
        ? 'Face ID wasn’t turned on. If you didn’t cancel, check that this phone has a passcode and that iCloud Keychain is on.'
        : `Couldn't turn on Face ID: ${error.message}`, 'error');
    }
    render();
  }

  async function turnOff() {
    if (!await verify()) return;
    credential = null;
    localStorage.removeItem(STORAGE_KEY);
    toast('Face ID is no longer needed to connect');
    render();
  }

  // iPhone can take several seconds to show its sheet, and asking again meanwhile would cancel the first request.
  // The switch moves with the finger, then shows how it turned out.
  button.addEventListener('change', async () => {
    if (button.getAttribute('aria-busy') === 'true') return render();
    button.setAttribute('aria-busy', 'true');
    await (credential ? turnOff() : turnOn());
    button.removeAttribute('aria-busy');
    render();
  });
  render();

  return {
    get required() { return !!credential; },
    get unlocked() { return unlocked; },
    /** Tapping again while the phone is asking joins the same question. */
    unlock() {
      asking ??= verify().then(yes => {
        asking = null;
        return (unlocked = yes);
      });
      return asking;
    },
    noteHidden() { hiddenAt = Date.now(); },
    noteVisible() {
      if (hiddenAt && Date.now() - hiddenAt > RELOCK_MS) unlocked = false;
      hiddenAt = null;
    }
  };
}
