(function () {
    var form = document.getElementById('intake-form');
    var select = document.getElementById('intake-need') || document.getElementById('intake-service');
    var subject = document.getElementById('intake-subject');
    var next = document.getElementById('intake-next');
    var status = document.getElementById('form-status');
    var button = document.getElementById('intake-submit');
    var turnstileSlot = document.getElementById('intake-turnstile');
    var turnstileStatus = document.getElementById('turnstile-status');

    function setTurnstileStatus(message) {
        if (turnstileStatus) turnstileStatus.textContent = message || '';
    }

    window.onIntakeTurnstileError = function () {
        setTurnstileStatus('The spam check did not finish. You can still send this message.');
        return true;
    };

    window.onIntakeTurnstileScriptError = function () {
        setTurnstileStatus('The spam check could not be loaded. You can still send this message.');
    };

    if (turnstileSlot) {
        // Loaded here rather than with a <script> tag so the error handler
        // needs no inline attribute (the Content-Security-Policy blocks those).
        var turnstileScript = document.createElement('script');
        turnstileScript.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js';
        turnstileScript.async = true;
        turnstileScript.onerror = window.onIntakeTurnstileScriptError;
        document.head.appendChild(turnstileScript);

        var turnstileTimer = window.setTimeout(function () {
            if (!window.turnstile) {
                setTurnstileStatus('The spam check could not be loaded. You can still send this message.');
            }
        }, 8000);
        var turnstilePoll = window.setInterval(function () {
            if (!window.turnstile) return;
            window.clearInterval(turnstilePoll);
            window.clearTimeout(turnstileTimer);
            if (turnstileStatus && turnstileStatus.textContent.indexOf('could not be loaded') !== -1) {
                turnstileStatus.textContent = '';
            }
        }, 200);
    }

    function turnstileWidgetId() {
        if (!turnstileSlot) return null;
        var field = turnstileSlot.querySelector('input[name="cf-turnstile-response"]');
        if (!field || !field.id || field.id.slice(-9) !== '_response') return null;
        return field.id.slice(0, -9);
    }

    function resetTurnstile() {
        if (!window.turnstile || typeof window.turnstile.reset !== 'function') return;
        var widgetId = turnstileWidgetId();
        if (!widgetId) return;
        window.turnstile.reset(widgetId);
    }

    if (next) {
        next.value = new URL('/contact/thanks/', window.location.href).href;
    }

    function syncSubject() {
        if (!subject || !select) return;
        var chosen = select.options[select.selectedIndex];
        if (select.value && chosen) {
            subject.value = 'White Rabbit Security scoping request: ' + chosen.text;
        } else {
            subject.value = 'White Rabbit Security scoping request';
        }
    }

    function mapRequestedNeed(requested) {
        var wanted = requested.toLowerCase();
        if (wanted === 'infosec' || wanted === 'ad' || wanted === 'audit') return 'Internal AD Audit';
        if (wanted === 'insurance' || wanted === 'cyber-insurance') return 'Cyber-Insurance Renewal';
        if (wanted === 'msp' || wanted === 'partner') return 'MSP Partner / White-Label';
        if (wanted === 'data' || wanted === 'hardware' || wanted === 'general' || wanted === 'other') return 'Other';
        return requested;
    }

    if (select) {
        var requested = new URLSearchParams(window.location.search).get('service')
            || new URLSearchParams(window.location.search).get('need');
        if (requested) {
            var mapped = mapRequestedNeed(requested);
            for (var i = 0; i < select.options.length; i++) {
                var option = select.options[i];
                if (option.value && (option.value === requested || option.value === mapped || option.value.toLowerCase() === requested.toLowerCase())) {
                    select.value = option.value;
                    break;
                }
            }
        }
        select.addEventListener('change', syncSubject);
        syncSubject();
    }

    if (!form || !window.fetch || !window.FormData) return;

    form.addEventListener('submit', function (event) {
        event.preventDefault();
        if (!form.checkValidity()) {
            form.reportValidity();
            return;
        }

        syncSubject();
        if (status) status.textContent = '';

        var idleLabel = button ? button.textContent : '';
        if (button) {
            button.disabled = true;
            button.setAttribute('aria-busy', 'true');
            button.textContent = 'Sending…';
        }

        var thanksUrl = new URL('/contact/thanks/', window.location.href).href;

        fetch(form.action, {
            method: 'POST',
            body: new FormData(form),
            headers: { Accept: 'application/json' }
        }).then(function (response) {
            if (response.ok) {
                var type = (response.headers.get('content-type') || '').toLowerCase();
                if (type.indexOf('application/json') === -1) {
                    window.location.assign(thanksUrl);
                    return null;
                }
                return response.json().then(function (payload) {
                    if (payload && payload.ok === false) {
                        var rejected = new Error('The message could not be sent. Please try again in a moment.');
                        rejected.formspree = true;
                        throw rejected;
                    }
                    window.location.assign(thanksUrl);
                });
            }
            return response.json().catch(function () {
                return {};
            }).then(function (payload) {
                var message = 'The message could not be sent. Please try again in a moment.';
                if (payload && Array.isArray(payload.errors)) {
                    var parts = payload.errors.map(function (error) {
                        return error && error.message ? error.message : '';
                    }).filter(Boolean);
                    if (parts.length) message = parts.join(' ');
                }
                var err = new Error(message);
                err.formspree = true;
                throw err;
            });
        }).catch(function (error) {
            resetTurnstile();
            if (status) {
                status.textContent = error && error.formspree
                    ? error.message
                    : 'The message could not be sent. Check your connection and try again.';
            }
            if (button) {
                button.disabled = false;
                button.removeAttribute('aria-busy');
                button.textContent = idleLabel;
            }
        });
    });
})();
