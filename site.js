if (location.hostname === 'remotetalkapp.github.io') {
  const target = new URL(document.querySelector('link[rel="canonical"]').href);
  target.search = location.search;
  target.hash = location.hash;
  location.replace(target.href);
}

const lang = document.querySelector('#lang');
const copy = [...document.querySelectorAll('[data-zh]')];
copy.forEach(node => { node.dataset.en = node.textContent; });

const players = [...document.querySelectorAll('[data-film]')].map(section => {
  const video = section.querySelector('video');
  const tier = section.dataset.film === 'basic' ? 'Basic' : 'Pro';
  const play = section.querySelector('.play');
  const chapters = [...section.querySelectorAll('[data-time]')];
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

  if (tier === 'Basic') document.querySelector('#watch').addEventListener('click', () => start(0));
  video.addEventListener('play', () => {
    for (const other of document.querySelectorAll('video')) {
      if (other !== video && !other.paused) other.pause();
    }
    play.hidden = true;
  });
  play.addEventListener('click', () => start());
  video.addEventListener('click', () => { if (!video.controls) start(); });
  video.addEventListener('timeupdate', highlight);
  video.addEventListener('ended', () => { play.hidden = false; });
  chapters.forEach(button => button.addEventListener('click', () => {
    start(Number(button.dataset.time));
    if (video.getBoundingClientRect().top < 0) video.scrollIntoView({ block: 'start' });
  }));

  return locale => {
    const zh = locale === 'zh';
    const aria = zh ? '播放 ' + tier + ' 演示' : 'Play ' + tier + ' demo';
    play.setAttribute('aria-label', aria);
    video.setAttribute('aria-label', aria);
    const src = localizedMedia(video.getAttribute('src'), locale);
    if (video.getAttribute('src') !== src) {
      video.pause();
      video.poster = localizedMedia(video.getAttribute('poster'), locale);
      video.src = src;
      section.querySelector('.video-link').href = src;
      video.load();
    }
    video.controls = false;
    play.hidden = false;
    highlight();
  };
});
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
  const guide = document.querySelector('#guide');
  if (guide) guide.href = 'https://github.com/RemoteTalkApp/RemoteTalk/blob/main/' +
    (zh ? 'README.zh-CN.md' : 'README.md');
  if (!players.length) return;
  document.querySelector('#build').href = 'https://github.com/RemoteTalkApp/RemoteTalk' +
    (zh ? '/blob/main/README.zh-CN.md#编译和运行' : '#build-and-run');
  const app = document.querySelector('#app-view');
  app.alt = zh ? 'RemoteTalk Basic 界面和登录超时示例指令' : 'RemoteTalk Basic with a sample login timeout prompt';
  app.src = localizedMedia(app.getAttribute('src'), locale);
  const pro = document.querySelector('#pro-view');
  pro.alt = zh ? 'RemoteTalk Pro 界面中的 AI 整理和项目词库' : 'RemoteTalk Pro with AI cleanup and project dictionaries';
  pro.src = localizedMedia(pro.getAttribute('src'), locale);
  for (const update of players) update(locale);
}

lang.addEventListener('click', () => {
  const locale = document.documentElement.lang === 'en' ? 'zh' : 'en';
  const url = new URL(location.href);
  if (locale === 'zh') url.searchParams.set('lang', 'zh');
  else url.searchParams.delete('lang');
  history.replaceState(null, '', url);
  localize(locale);
});
localize(new URLSearchParams(location.search).get('lang') === 'zh' ? 'zh' : 'en');

const learning = document.querySelector('.learn-demo');
if (learning) {
  const choices = learning.querySelectorAll('[data-choice]');
  const results = learning.querySelectorAll('.learn-result p');
  for (const button of choices) {
    button.setAttribute('aria-pressed', 'false');
    button.addEventListener('click', () => {
      for (const choice of choices) choice.setAttribute('aria-pressed', String(choice === button));
      for (const result of results) result.hidden = result.dataset.result !== button.dataset.choice;
    });
  }
  learning.querySelector('.learn-actions').hidden = false;
}

const switcher = document.querySelector('.switch-demo');
if (switcher) {
  const panes = [...switcher.querySelectorAll('.pane')];
  const tabs = [...new Set(panes.map(pane => pane.dataset.tab))];
  let selected = 1;
  let active = 0;
  function renderSwitch() {
    panes.forEach((pane, index) => pane.setAttribute('aria-pressed', String(selected === index)));
    const current = panes[active];
    const label = document.documentElement.lang === 'en' ? 'Active' : '当前会话';
    switcher.querySelector('output').textContent = label + '  ›  ' + current.dataset.tab + ' / ' + current.dataset.agent;
  }
  function navigate(key) {
    const tab = panes[selected].dataset.tab;
    const siblings = panes.filter(pane => pane.dataset.tab === tab);
    if (key === 'Enter') active = selected;
    else if (key === 'Escape') selected = active;
    else if (key === 'ArrowDown' || key === 'ArrowUp') {
      const next = (tabs.indexOf(tab) + (key === 'ArrowDown' ? 1 : -1) + tabs.length) % tabs.length;
      selected = panes.findIndex(pane => pane.dataset.tab === tabs[next]);
    } else if (key === 'ArrowLeft' || key === 'ArrowRight') {
      const step = key === 'ArrowRight' ? 1 : -1;
      selected = panes.indexOf(siblings[(siblings.indexOf(panes[selected]) + step + siblings.length) % siblings.length]);
    }
    renderSwitch();
  }
  panes.forEach((pane, index) => pane.addEventListener('click', () => {
    selected = index;
    renderSwitch();
  }));
  switcher.querySelectorAll('[data-key]').forEach(button => {
    button.addEventListener('click', () => navigate(button.dataset.key));
  });
  switcher.addEventListener('keydown', event => {
    if (['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Escape'].includes(event.key) ||
        (event.key === 'Enter' && event.target.matches('.pane'))) {
      event.preventDefault();
      navigate(event.key);
    }
  });
  lang.addEventListener('click', renderSwitch);
  renderSwitch();
}
