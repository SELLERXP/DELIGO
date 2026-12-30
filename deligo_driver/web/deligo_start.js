(() => {
  'use strict';
  let ready = false;
  const panel = document.getElementById('deligo-start');
  const status = document.getElementById('deligo-status');
  const hint = document.getElementById('deligo-hint');
  const retry = document.getElementById('deligo-retry');
  const bar = document.getElementById('deligo-progress');
  const warning = (kind) => {
    if (ready) return;
    status.textContent = kind === 'script'
      ? 'تعذر تحميل ملفات التطبيق.'
      : 'استغرق بدء التطبيق وقتًا أطول من المتوقع.';
    hint.textContent = kind === 'script'
      ? 'Fichiers introuvables. Vérifiez le serveur.'
      : 'Vérifiez la connexion ou réessayez. Code: WEB-START-60';
    bar.hidden = true;
    retry.hidden = false;
  };
  retry.addEventListener('click', () => location.reload());
  const timer = setTimeout(() => warning('timeout'), 60000);
  window.addEventListener('flutter-first-frame', () => {
    ready = true;
    clearTimeout(timer);
    panel.remove();
  }, { once: true });
  window.addEventListener('error', (event) => {
    if (event.target && event.target.id === 'deligo-bootstrap') warning('script');
  }, true);
})();
