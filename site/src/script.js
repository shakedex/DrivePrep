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
const say = word => { button.dataset.word = word; button.querySelector('span').textContent = word; button.hidden = false; };
const play = () => film.play().catch(() => say('Play'));
film.addEventListener('playing', () => { if (!film.isConnected) document.querySelector('.screen').append(film); say('Pause'); });
film.addEventListener('pause', () => { if (!film.ended) say('Play'); });
film.addEventListener('ended', () => say('Play again'));
button.addEventListener('click', () => { if (film.paused) play(); else film.pause(); });
for (const change of [inDark, onPhone]) change.addEventListener('change', () => { const playing = !film.paused; film.remove(); load(); say('Play'); if (playing) play(); });
load();
if (still) say('Play'); else whenSeen(document.querySelector('.window'), .4, play);

// Calls draw with the time since the start, once a frame, up to and including the end. When the browser is held up, the clock
// waits too, so nothing is skipped.
const run = (length, draw) => {
  let time = 0;
  let last;
  const frame = now => {
    time = Math.min(time + Math.min(now - (last ?? now), 50), length);
    last = now;
    draw(time);
    if (time < length) requestAnimationFrame(frame);
  };
  requestAnimationFrame(frame);
};
const share = (time, from, length) => Math.min(Math.max((time - from) / length, 0), 1);
// A number that has arrived.
const land = number => {
  delete number.dataset.now;
  number.animate({ transform: ['none', 'scale(1.03)', 'none'], transformOrigin: ['0 60%', '0 60%', '0 60%'] }, { duration: 420, easing: 'ease-out' });
};

// The two cables. Both copies start together and run on one clock, so the long one takes 21 times as long.
const race = document.querySelector('.race');
const plugIn = 500;
const perMinute = 4500 / 278;
const clock = minutes => minutes < 60 ? `${minutes} min` : `${Math.floor(minutes / 60)} hr, ${minutes % 60} min`;
if (!still) {
  const copies = [...race.querySelectorAll('.run')].map(copy => {
    const number = copy.querySelector('strong');
    number.dataset.now = clock(0);
    const tips = [...copy.querySelectorAll('.tip')].map(tip => {
      const cable = document.querySelector(tip.previousElementSibling.getAttribute('href').replace('#c', '#p').replace('#n', '#q'));
      return { tip, cable, length: cable.getTotalLength() };
    });
    return { copy, number, tips, minutes: Number(number.dataset.minutes), done: false };
  });
  race.classList.add('ready');
  whenSeen(race, .5, () => run(plugIn + 278 * perMinute, time => {
    const pushed = share(time, 0, plugIn);
    // Goes a little too far, then sits.
    race.style.setProperty('--away', (1 - pushed) ** 2 * (1 - 2.2 * pushed));
    for (const each of copies) {
      if (each.done || pushed < 1) continue;
      const copied = share(time, plugIn, each.minutes * perMinute);
      each.copy.classList.toggle('copying', copied < 1);
      each.copy.style.setProperty('--out', 1 - copied);
      for (const { tip, cable, length } of each.tips) {
        const { x, y } = cable.getPointAtLength(copied * length);
        tip.setAttribute('cx', x);
        tip.setAttribute('cy', y);
      }
      each.number.dataset.now = clock(Math.floor(copied * each.minutes));
      if (copied === 1) { each.done = true; land(each.number); }
    }
  }));
}

// The drive that slows down. 54 GB at 240 MB/s takes 4.5 times as long as 46 GB at 930, and so it does here.
const drop = document.querySelector('.drop');
const [high, low] = drop.children;
const quick = 900;
const crawl = quick * (54 / 240) / (46 / 930);
if (!still) {
  const [first, then] = [high, low].map(part => part.querySelector('b'));
  const written = high.querySelector('span');
  const speed = (number, value) => { number.dataset.now = `${Math.round(value)} MB/s`; };
  // A real reading never stands still.
  const waver = time => Math.sin(Math.floor(time / 130) * 2.4);
  speed(first, 0);
  drop.classList.add('ready');
  whenSeen(drop, .5, () => run(quick + crawl, time => {
    if (first.dataset.now) {
      const part = share(time, 0, quick);
      high.style.setProperty('--rest', `${100 - part * 100}%`);
      speed(first, 930 * (1 - (1 - share(time, 0, 350)) ** 3) + 9 * waver(time));
      written.dataset.now = `the first ${Math.round(part * 46)} GB`;
      if (part === 1) { delete written.dataset.now; land(first); }
    }
    if (time <= quick) return;
    const part = share(time, quick, crawl);
    const fallen = 1 - (1 - share(time, quick, 1900)) ** 3;
    const now = 930 - 690 * fallen;
    low.style.setProperty('--rest', `${100 - part * 100}%`);
    low.style.setProperty('--speed', `${now / 9.3}%`);
    speed(then, now + 5 * waver(time));
    if (part === 1) land(then);
  }));
}
