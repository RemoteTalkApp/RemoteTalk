if (location.hostname === 'remotetalkapp.github.io') {
  const target = new URL(document.querySelector('link[rel="canonical"]').href);
  target.search = location.search;
  target.hash = location.hash;
  location.replace(target.href);
}

const video = document.querySelector('video');
const play = document.querySelector('.play');
const lang = document.querySelector('#lang');
const chapters = [...document.querySelectorAll('[data-time]')];
const copy = [...document.querySelectorAll('[data-zh]')];
copy.forEach(node => { node.dataset.en = node.textContent; });

function highlight() {
  const current = chapters.filter(button => Number(button.dataset.time) <= video.currentTime).pop();
  for (const button of chapters) {
    if (button === current) button.setAttribute('aria-current', 'step');
    else button.removeAttribute('aria-current');
  }
}

function start(at) {
  if (typeof at === 'number') video.currentTime = at;
  video.controls = true;
  play.hidden = true;
  video.play().catch(() => { if (video.paused) play.hidden = false; });
}

// Change only the language, keeping the asset version from the page.
function localizedMedia(path, locale) {
  return path.replace(/-(en|zh)(?=\.)/, '-' + locale);
}

function localize(locale) {
  const zh = locale === 'zh';
  document.documentElement.lang = zh ? 'zh-Hans' : 'en';
  lang.textContent = zh ? 'English' : '中文';
  lang.lang = zh ? 'en' : 'zh-Hans';
  lang.title = zh ? '切换语言' : 'Switch language';
  copy.forEach(node => { node.textContent = node.dataset[locale]; });
  for (const link of document.querySelectorAll('a[data-local]')) {
    link.search = zh ? '?lang=zh' : '';
  }
  if (!video) return;
  document.querySelector('#build').href = 'https://github.com/RemoteTalkApp/RemoteTalk' +
    (zh ? '/blob/main/README.zh-CN.md#编译和运行' : '#build-and-run');
  const app = document.querySelector('#app-view');
  app.alt = zh ? 'RemoteTalk Basic 界面和登录超时示例指令' : 'RemoteTalk Basic with a sample login timeout prompt';
  app.src = localizedMedia(app.getAttribute('src'), locale);
  const pro = document.querySelector('#pro-view');
  pro.alt = zh ? 'RemoteTalk Pro 界面中的 AI 整理和项目词库' : 'RemoteTalk Pro with AI cleanup and project dictionaries';
  pro.src = localizedMedia(pro.getAttribute('src'), locale);
  play.setAttribute('aria-label', zh ? '播放演示' : 'Play demo');
  video.setAttribute('aria-label', zh ? 'RemoteTalk 操作演示' : 'RemoteTalk demonstration');
  const src = localizedMedia(video.getAttribute('src'), locale);
  if (video.getAttribute('src') !== src) {
    video.pause();
    video.poster = localizedMedia(video.getAttribute('poster'), locale);
    video.src = src;
    document.querySelector('#video-link').href = src;
    video.load();
  }
  video.controls = false;
  play.hidden = false;
  highlight();
}

lang.addEventListener('click', () => {
  const locale = document.documentElement.lang === 'en' ? 'zh' : 'en';
  const url = new URL(location.href);
  if (locale === 'zh') url.searchParams.set('lang', 'zh');
  else url.searchParams.delete('lang');
  history.replaceState(null, '', url);
  localize(locale);
});
if (video) {
  document.querySelector('#watch').addEventListener('click', () => start(0));
  play.addEventListener('click', () => start());
  video.addEventListener('click', () => { if (!video.controls) start(); });
  video.addEventListener('timeupdate', highlight);
  video.addEventListener('ended', () => { play.hidden = false; });
  chapters.forEach(button => button.addEventListener('click', () => {
    start(Number(button.dataset.time));
    if (video.getBoundingClientRect().top < 0) video.scrollIntoView({ block: 'start' });
  }));
}
localize(new URLSearchParams(location.search).get('lang') === 'zh' ? 'zh' : 'en');
