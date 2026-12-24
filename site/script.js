// The page works without any of this: the download links already point at a disk image.
const still = matchMedia('(prefers-reduced-motion: reduce)').matches;
const dark = matchMedia('(prefers-color-scheme: dark)');

// Point the download links at the newest version.
const releases = 'https://github.com/shakedex/DrivePrep/releases/download/';
fetch('https://api.github.com/repos/shakedex/DrivePrep/releases/latest')
  .then(reply => reply.ok ? reply.json() : Promise.reject(reply.status))
  .then(({ tag_name, assets }) => {
    const image = assets.find(file => file.name.endsWith('.dmg'))?.browser_download_url;
    if (!image?.startsWith(releases)) return;
    document.querySelectorAll('[data-download]').forEach(link => { link.href = image; });
    document.querySelector('[data-version]').textContent = tag_name.replace(/^v/, '');
  })
  .catch(() => {});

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

// The film of the app formatting three drives. It plays once.
const view = document.querySelector('.window');
const replay = document.querySelector('.replay');
const film = document.createElement('video');
film.muted = true;
film.playsInline = true;
film.setAttribute('aria-hidden', 'true');
const load = () => { film.src = `img/format-${dark.matches ? 'dark' : 'light'}.mp4`; };
// On a phone only part of the window fits: first the sheet, then the drives turning Ready.
const show = x => view.scrollTo({ left: x * view.scrollWidth - view.clientWidth / 2, behavior: still ? 'auto' : 'smooth' });
// Arrow keys can move it too, where there is something to move.
const reach = () => { if (view.scrollWidth > view.clientWidth) view.tabIndex = 0; else view.removeAttribute('tabindex'); };
addEventListener('resize', reach);
reach();
let moved;
const play = () => {
  moved = false;
  show(.5);
  replay.hidden = true;
  film.currentTime = 0;
  film.play().catch(() => { replay.textContent = 'Play'; replay.hidden = false; });
};
film.addEventListener('playing', () => { if (!film.isConnected) document.querySelector('.screen').append(film); });
film.addEventListener('timeupdate', () => { if (!moved && film.currentTime > 3.4) { moved = true; show(1); } });
film.addEventListener('ended', () => { replay.textContent = 'Play again'; replay.hidden = false; });
replay.addEventListener('click', play);
dark.addEventListener('change', () => { film.remove(); load(); if (!still) play(); });
load();
if (still) { replay.textContent = 'Play'; replay.hidden = false; show(1); } else { show(.5); whenSeen(view, .4, play); }

// The two cables.
const race = document.querySelector('.race');
if (!still) {
  race.classList.add('ready');
  whenSeen(race, .3, () => race.classList.add('go'));
}
