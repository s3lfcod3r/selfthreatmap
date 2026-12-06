// Aus setup.html ausgelagert (CSP ohne 'unsafe-inline').
    window.AUTH_PAGE = 'setup';
    var q = new URLSearchParams(location.search);
    var errCode = q.get('err') || '';

    // Fehlermeldung (Server-Code) bei jedem Sprachwechsel neu übersetzen
    window.onAuthI18n = function () {
      if (!errCode) return;
      var m = document.getElementById('msg'); m.className = 'msg err';
      m.textContent = (errCode === 'pw_mismatch')
        ? authT('pw_mismatch')
        : (authT('err_' + errCode) !== 'err_' + errCode ? authT('err_' + errCode) : authT('err_generic'));
    };

    document.getElementById('f').addEventListener('submit', function (e) {
      var p = document.getElementById('p').value, p2 = document.getElementById('p2').value;
      if (p !== p2) {
        e.preventDefault();
        var m = document.getElementById('msg'); m.className = 'msg err';
        m.textContent = (window.authT ? authT('pw_mismatch') : 'Die Passwörter stimmen nicht überein.');
      }
    });
