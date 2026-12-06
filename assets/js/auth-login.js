// Aus login.html ausgelagert (CSP ohne 'unsafe-inline').
    window.AUTH_PAGE = 'login';
    var has2fa = false;
    var q = new URLSearchParams(location.search);
    var errMode = q.get('error') ? (q.get('retry') ? 'retry' : 'login') : '';
    var retryN = q.get('retry') || '';

    // Dynamische Texte bei jedem Sprachwechsel neu setzen
    window.onAuthI18n = function () {
      var foot = document.getElementById('foot');
      if (foot) foot.textContent = has2fa ? authT('login_foot_2fa') : authT('login_foot_pw');
      var e = document.getElementById('err');
      if (e && errMode) {
        e.classList.add('show');
        e.textContent = errMode === 'retry'
          ? authT('login_retry').replace('{n}', retryN)
          : authT('login_err');
      }
    };

    // Erststart -> Setup; 2FA-Feld nur zeigen wenn aktiviert
    fetch('/auth/status', {cache:'no-store'}).then(function(r){return r.json();}).then(function(s){
      if (!s.setup_done) { location.href = '/auth/setup'; return; }
      if (s.totp_enabled) {
        has2fa = true;
        document.getElementById('totp-wrap').style.display = '';
        document.getElementById('t').setAttribute('required','');
      }
      if (window.onAuthI18n) window.onAuthI18n();
    }).catch(function(){});
