(function () {
    // Paste the live Cal.com or Calendly URL here, then save.
    // Example: var CAL_BOOKING_URL = 'https://cal.com/your-name/15min';
    // Leave this empty to keep the on-site scoping form as the booking path.
    var CAL_BOOKING_URL = '';

    function isLiveBookingUrl(url) {
        return typeof url === 'string' && /^https:\/\//i.test(url.trim());
    }

    var liveUrl = isLiveBookingUrl(CAL_BOOKING_URL) ? CAL_BOOKING_URL.trim() : '';
    var calendarBlocks = document.querySelectorAll('[data-calendar-booking]');
    var calendarLinks = document.querySelectorAll('[data-cal-link]');
    var formLeads = document.querySelectorAll('[data-booking-form-lead]');

    for (var i = 0; i < calendarLinks.length; i++) {
        if (liveUrl) {
            calendarLinks[i].setAttribute('href', liveUrl);
            calendarLinks[i].setAttribute('target', '_blank');
            calendarLinks[i].setAttribute('rel', 'noopener noreferrer');
        }
    }

    for (var j = 0; j < calendarBlocks.length; j++) {
        calendarBlocks[j].hidden = !liveUrl;
    }

    for (var k = 0; k < formLeads.length; k++) {
        formLeads[k].hidden = !!liveUrl;
    }
})();
