// Aus settings.html ausgelagert (CSP ohne 'unsafe-inline').
    window.AUTH_PAGE = 'settings';
    const $ = id => document.getElementById(id);
    let pendingSecret = null;
    let lastTotp = null;

    const tt = k => (window.authT ? authT(k) : k);
    function errText(code){
      if (!code) return tt('err_generic');
      const v = tt('err_' + code);
      return v === 'err_' + code ? tt('err_generic') : v;
    }
    function show(el, kind, text){ el.className = 'msg ' + kind; el.textContent = text; }

    async function api(path, body){
      const res = await fetch(path, {
        method:'POST', headers:{'Content-Type':'application/json'},
        credentials:'same-origin', body: JSON.stringify(body||{})
      });
      if (res.status === 401){ location.href = '/auth/login'; return {ok:false, code:'session'}; }
      return res.json();
    }

    function renderBadge(){
      const b = $('acc-2fa'); if (!b || lastTotp === null) return;
      b.className = 'badge ' + (lastTotp ? 'on' : 'off');
      b.textContent = lastTotp ? tt('badge_on') : tt('badge_off');
    }
    window.onAuthI18n = renderBadge;  // bei Sprachwechsel Badge neu setzen

    async function loadStatus(){
      const res = await fetch('/auth/status', {credentials:'same-origin', cache:'no-store'});
      const s = await res.json();
      $('acc-user').textContent = s.username || '—';
      lastTotp = !!s.totp_enabled;
      renderBadge();
      if (lastTotp){ $('twofa-off').classList.add('hidden'); $('twofa-on').classList.remove('hidden'); }
      else { $('twofa-off').classList.remove('hidden'); $('twofa-on').classList.add('hidden'); }
    }

    // Passwort ändern
    $('btn-pw').addEventListener('click', async ()=>{
      const cur=$('cur').value, n1=$('new1').value, n2=$('new2').value;
      if (n1 !== n2){ show($('pw-msg'),'err',tt('msg_pw_mismatch')); return; }
      if (n1.length < 8){ show($('pw-msg'),'err',tt('msg_pw_short')); return; }
      const r = await api('/auth/password', {current:cur, new:n1});
      show($('pw-msg'), r.ok?'ok':'err', r.ok?tt('msg_pw_ok'):errText(r.code));
      if (r.ok){ $('cur').value=$('new1').value=$('new2').value=''; }
    });

    // 2FA einrichten — Secret + QR holen
    $('btn-2fa-start').addEventListener('click', async ()=>{
      const r = await api('/auth/2fa/init', {});
      if (!r.ok){ show($('twofa-msg'),'err', errText(r.code)); return; }
      pendingSecret = r.secret;
      $('qr').innerHTML = '';
      try {
        const qr = qrcode(0, 'M'); qr.addData(r.otpauth_url); qr.make();
        $('qr').innerHTML = qr.createImgTag(5, 8);
      } catch(e){ $('qr').textContent = tt('msg_qr_err'); }
      $('secret-text').textContent = r.secret;
      $('qr-area').classList.add('show');
    });

    // 2FA aktivieren
    $('btn-2fa-enable').addEventListener('click', async ()=>{
      const code = $('enable-code').value.trim();
      const r = await api('/auth/2fa/enable', {secret:pendingSecret, code});
      if (r.ok){ show($('twofa-msg'),'ok',tt('msg_2fa_on')); $('qr-area').classList.remove('show'); await loadStatus(); }
      else show($('twofa-msg'),'err', errText(r.code));
    });

    // 2FA deaktivieren
    $('btn-2fa-disable').addEventListener('click', async ()=>{
      const r = await api('/auth/2fa/disable', {password:$('dis-pw').value});
      if (r.ok){ show($('twofa-msg'),'ok',tt('msg_2fa_off')); $('dis-pw').value=''; await loadStatus(); }
      else show($('twofa-msg'),'err', errText(r.code));
    });

    loadStatus();
