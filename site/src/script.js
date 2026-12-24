import dark from './img/film-dark.mp4';
import darkSmall from './img/film-dark-small.mp4';
import light from './img/film-light.mp4';
import lightSmall from './img/film-light-small.mp4';

// The page works without any of this.
const still = matchMedia('(prefers-reduced-motion: reduce)').matches;

// A disk image is no use on a phone, so offer to pass the page on.
const send = document.querySelector('.send');
if (navigator.share && matchMedia('(pointer: coarse) and (max-width: 860px)').matches) {
  send.hidden = false;
  send.addEventListener('click', () => {
    navigator.share({ title: 'DrivePrep for Mac', url: location.origin + location.pathname }).catch(() => {});
  });
}

const whenSeen = (element, share, action) => new IntersectionObserver((entries, watcher) => {
  if (!entries.some(entry => entry.isIntersecting)) return;
  watcher.disconnect();
  action();
}, { threshold: share }).observe(element);

// The film of the app at work. It plays once.
const button = document.querySelector('.replay');
const inDark = matchMedia('(prefers-color-scheme: dark)');
const onPhone = matchMedia('(max-width: 700px)');
const film = document.createElement('video');
film.muted = true;
film.playsInline = true;
film.setAttribute('aria-hidden', 'true');
const load = () => { film.src = inDark.matches ? (onPhone.matches ? darkSmall : dark) : (onPhone.matches ? lightSmall : light); };
const say = word => { button.textContent = word; button.hidden = false; };
const play = () => film.play().catch(() => say('Play'));
film.addEventListener('playing', () => { if (!film.isConnected) document.querySelector('.screen').append(film); say('Pause'); });
film.addEventListener('pause', () => { if (!film.ended) say('Play'); });
film.addEventListener('ended', () => say('Play again'));
button.addEventListener('click', () => { if (film.paused) play(); else film.pause(); });
for (const change of [inDark, onPhone]) change.addEventListener('change', () => { const playing = !film.paused; film.remove(); load(); say('Play'); if (playing) play(); });
load();
if (still) say('Play'); else whenSeen(document.querySelector('.window'), .4, play);

// The two cables.
const race = document.querySelector('.race');
if (!still) {
  race.classList.add('ready');
  whenSeen(race, .3, () => race.classList.add('go'));
}
