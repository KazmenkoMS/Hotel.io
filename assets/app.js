(function () {
  const HOTEL = {
    name: "Legend Harbor Hotel",
    location: "St. Petersburg, Russia",
    description:
      "A boutique waterfront stay with a calm booking flow, warm interiors, and room types designed for short city breaks and focused work trips.",
    contact: "+7 (812) 555-01-24 · reservations@legendharbor.demo",
  };

  function $(selector, scope) {
    return (scope || document).querySelector(selector);
  }

  function $all(selector, scope) {
    return Array.from((scope || document).querySelectorAll(selector));
  }

  function escapeHtml(value) {
    return String(value ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function parseQuery() {
    const params = new URLSearchParams(window.location.search);
    return {
      roomId: params.get("roomId") || "",
      checkIn: params.get("checkIn") || "",
      checkOut: params.get("checkOut") || "",
      guests: Number(params.get("guests") || 0),
      bookingId: params.get("bookingId") || "",
      returnTo: params.get("returnTo") || "",
    };
  }

  function queryString(values) {
    const params = new URLSearchParams();
    Object.keys(values).forEach(function (key) {
      const value = values[key];
      if (value !== "" && value !== null && value !== undefined) {
        params.set(key, value);
      }
    });
    return params.toString();
  }

  function navigate(path, values) {
    const query = queryString(values || {});
    window.location.href = query ? `${path}?${query}` : path;
  }

  function formatCurrency(value) {
    return new Intl.NumberFormat("en-US", {
      style: "currency",
      currency: "RUB",
      maximumFractionDigits: 0,
    }).format(value || 0);
  }

  function formatDate(value) {
    if (!value) {
      return "";
    }

    const [year, month, day] = value.split("-").map(Number);
    const date = new Date(year, month - 1, day);
    return new Intl.DateTimeFormat("en-US", {
      month: "short",
      day: "numeric",
      year: "numeric",
    }).format(date);
  }

  function addDays(value, days) {
    const [year, month, day] = value.split("-").map(Number);
    const date = new Date(year, month - 1, day);
    date.setDate(date.getDate() + days);
    return [
      date.getFullYear(),
      String(date.getMonth() + 1).padStart(2, "0"),
      String(date.getDate()).padStart(2, "0"),
    ].join("-");
  }

  function getToday() {
    const now = new Date();
    return [
      now.getFullYear(),
      String(now.getMonth() + 1).padStart(2, "0"),
      String(now.getDate()).padStart(2, "0"),
    ].join("-");
  }

  function nightsBetween(checkIn, checkOut) {
    const start = new Date(checkIn + "T00:00:00");
    const end = new Date(checkOut + "T00:00:00");
    return Math.round((end - start) / 86400000);
  }

  async function api(path, options) {
    const init = Object.assign(
      {
        headers: {},
      },
      options || {}
    );

    if (init.body && typeof init.body !== "string") {
      init.body = JSON.stringify(init.body);
      init.headers["Content-Type"] = "application/json";
    }

    const response = await fetch(path, init);
    const text = await response.text();
    let data = {};

    if (text) {
      try {
        data = JSON.parse(text);
      } catch (error) {
        data = { raw: text };
      }
    }

    if (!response.ok) {
      throw new Error(data.error || `Request failed with status ${response.status}.`);
    }

    return data;
  }

  function setChrome() {
    $all("[data-hotel-name]").forEach(function (node) {
      node.textContent = HOTEL.name;
    });
    $all("[data-hotel-location]").forEach(function (node) {
      node.textContent = HOTEL.location;
    });
    $all("[data-hotel-description]").forEach(function (node) {
      node.textContent = HOTEL.description;
    });
    $all("[data-hotel-contact]").forEach(function (node) {
      node.textContent = HOTEL.contact;
    });
  }

  function setActiveNav(page) {
    $all("[data-nav]").forEach(function (link) {
      link.classList.toggle("is-active", link.getAttribute("data-nav") === page);
    });
  }

  function loginHref() {
    return `login.html?${queryString({ returnTo: window.location.pathname.split("/").pop() + window.location.search })}`;
  }

  function registerHref() {
    return `register.html?${queryString({ returnTo: window.location.pathname.split("/").pop() + window.location.search })}`;
  }

  function bindAuthChrome(session) {
    const isAuthed = Boolean(session && session.authenticated);
    const isAdmin = isAuthed && session.user.role === "admin";

    $all("[data-guest-only]").forEach(function (node) {
      node.classList.toggle("is-hidden", isAuthed);
    });
    $all("[data-auth-only]").forEach(function (node) {
      node.classList.toggle("is-hidden", !isAuthed);
    });
    $all("[data-admin-only]").forEach(function (node) {
      node.classList.toggle("is-hidden", !isAdmin);
    });

    $all("[data-login-link]").forEach(function (node) {
      node.setAttribute("href", loginHref());
    });
    $all("[data-register-link]").forEach(function (node) {
      node.setAttribute("href", registerHref());
    });

    const welcome = $("#sessionGreeting");
    if (welcome) {
      welcome.textContent = isAuthed ? `Signed in as ${session.user.fullName}` : "Sign in to manage your bookings.";
    }

    $all('[data-action="logout"]').forEach(function (node) {
      node.addEventListener("click", async function (event) {
        event.preventDefault();
        await api("/api/logout", { method: "POST" });
        navigate("index.html");
      });
    });
  }

  function wireSearchForm(form, defaults) {
    if (!form) {
      return;
    }

    const checkIn = form.elements.namedItem("checkIn");
    const checkOut = form.elements.namedItem("checkOut");
    const guests = form.elements.namedItem("guests");
    const today = getToday();

    checkIn.min = today;
    checkOut.min = addDays(today, 1);
    checkIn.value = defaults.checkIn || addDays(today, 1);
    checkOut.value = defaults.checkOut || addDays(checkIn.value, 2);
    guests.value = String(defaults.guests || 2);

    checkIn.addEventListener("change", function () {
      checkOut.min = addDays(checkIn.value, 1);
      if (!checkOut.value || checkOut.value <= checkIn.value) {
        checkOut.value = addDays(checkIn.value, 1);
      }
    });
  }

  function readSearch(form) {
    return {
      checkIn: form.elements.namedItem("checkIn").value,
      checkOut: form.elements.namedItem("checkOut").value,
      guests: Number(form.elements.namedItem("guests").value),
    };
  }

  function validateSearch(search) {
    if (!search.checkIn || !search.checkOut) {
      return "Choose both check-in and check-out dates.";
    }
    if (search.guests < 1) {
      return "Choose at least one guest.";
    }
    if (search.checkIn < getToday()) {
      return "Check-in cannot be in the past.";
    }
    if (nightsBetween(search.checkIn, search.checkOut) <= 0) {
      return "Check-out must be later than check-in.";
    }
    return "";
  }

  function renderHome(session) {
    const form = $("#searchForm");
    const featured = $("#featuredRooms");
    const stats = $("#homeStats");
    const message = $("#searchMessage");
    wireSearchForm(form, { checkIn: addDays(getToday(), 1), checkOut: addDays(getToday(), 3), guests: 2 });

    form.addEventListener("submit", function (event) {
      event.preventDefault();
      const search = readSearch(form);
      const issue = validateSearch(search);
      if (issue) {
        message.textContent = issue;
        return;
      }

      navigate("rooms.html", search);
    });

    featured.innerHTML = `
      <article class="feature-card feature-card--sea">
        <p class="eyebrow">Fast direct booking</p>
        <h3>3 steps <span>search, book, confirm</span></h3>
        <p>Pick dates, compare room types, and finish the stay in one short flow.</p>
      </article>
      <article class="feature-card feature-card--dune">
        <p class="eyebrow">Real database</p>
        <h3>SQLite <span>users and bookings</span></h3>
        <p>Reservations, room inventory, and customer accounts are stored on the server.</p>
      </article>
      <article class="feature-card feature-card--sunset">
        <p class="eyebrow">Customer area</p>
        <h3>${session && session.authenticated ? "My bookings" : "Login & register"} <span>simple account flow</span></h3>
        <p>${session && session.authenticated ? "Open your booking history or make a new reservation." : "Create an account to book and manage your stay."}</p>
      </article>
    `;

    stats.innerHTML = `
      <div><dt>Booking model</dt><dd>Direct</dd></div>
      <div><dt>Account flow</dt><dd>${session && session.authenticated ? "Active" : "Ready"}</dd></div>
      <div><dt>Admin access</dt><dd>Seeded</dd></div>
    `;
  }

  async function renderRooms() {
    const params = parseQuery();
    const form = $("#refineSearchForm");
    const grid = $("#roomsGrid");
    const summary = $("#resultsSummary");
    const notice = $("#resultsNotice");

    wireSearchForm(form, {
      checkIn: params.checkIn || addDays(getToday(), 1),
      checkOut: params.checkOut || addDays(getToday(), 3),
      guests: params.guests || 2,
    });

    form.addEventListener("submit", function (event) {
      event.preventDefault();
      const search = readSearch(form);
      const issue = validateSearch(search);
      if (issue) {
        notice.textContent = issue;
        return;
      }

      navigate("rooms.html", search);
    });

    const issue = validateSearch({
      checkIn: form.elements.namedItem("checkIn").value,
      checkOut: form.elements.namedItem("checkOut").value,
      guests: Number(form.elements.namedItem("guests").value),
    });

    if (issue) {
      notice.textContent = issue;
      grid.innerHTML = `<article class="empty-state"><h3>No results yet</h3><p>Pick valid stay details above to load the room list.</p></article>`;
      return;
    }

    const data = await api(`/api/rooms?${queryString(readSearch(form))}`);
    summary.innerHTML = `
      <div class="summary-pill">${escapeHtml(formatDate(data.checkIn))} to ${escapeHtml(formatDate(data.checkOut))}</div>
      <div class="summary-pill">${data.guests} guest${data.guests === 1 ? "" : "s"} · ${data.nights} night${data.nights === 1 ? "" : "s"}</div>
    `;
    notice.textContent = `${data.rooms.length} room type${data.rooms.length === 1 ? "" : "s"} matched your search.`;

    if (!data.rooms.length) {
      grid.innerHTML = `<article class="empty-state"><h3>No matching rooms</h3><p>Try a different guest count or adjust the dates.</p></article>`;
      return;
    }

    grid.innerHTML = data.rooms
      .map(function (room) {
        const soldOut = room.availableCount < 1;
        return `
          <article class="room-card room-card--${escapeHtml(room.accent)}">
            <div class="room-card__head">
              <div>
                <p class="eyebrow">Capacity ${room.capacity} guests</p>
                <h3>${escapeHtml(room.name)}</h3>
              </div>
              <span class="status-chip ${soldOut ? "status-chip--warning" : "status-chip--success"}">${soldOut ? "Sold out" : `${room.availableCount} left`}</span>
            </div>
            <p class="room-card__body">${escapeHtml(room.description)}</p>
            <div class="tag-row">
              ${room.amenities.map(function (item) { return `<span class="tag">${escapeHtml(item)}</span>`; }).join("")}
            </div>
            <div class="price-strip">
              <div><strong>${formatCurrency(room.price)}</strong><span>per night</span></div>
              <div><strong>${formatCurrency(room.totalPrice)}</strong><span>stay total</span></div>
            </div>
            <div class="card-actions">
              <a class="button ${soldOut ? "button--ghost is-disabled" : ""}" href="${soldOut ? "#" : `booking.html?${queryString({ roomId: room.id, checkIn: data.checkIn, checkOut: data.checkOut, guests: data.guests })}`}">${soldOut ? "Unavailable" : "Book this room"}</a>
            </div>
          </article>
        `;
      })
      .join("");
  }

  async function renderBooking(session) {
    const params = parseQuery();
    const form = $("#bookingForm");
    const summary = $("#bookingSummary");
    const message = $("#bookingMessage");

    if (!session.authenticated) {
      summary.innerHTML = `
        <article class="empty-state">
          <h3>Sign in to complete your booking</h3>
          <p>This version stores real reservations in the database, so booking requires an account.</p>
          <div class="card-actions">
            <a class="button" href="${escapeHtml(loginHref())}">Login</a>
            <a class="button button--ghost" href="${escapeHtml(registerHref())}">Register</a>
          </div>
        </article>
      `;
      form.classList.add("is-hidden");
      return;
    }

    try {
      const data = await api(`/api/rooms/${params.roomId}?${queryString({ checkIn: params.checkIn, checkOut: params.checkOut, guests: params.guests })}`);

      summary.innerHTML = `
        <article class="summary-card">
          <p class="eyebrow">Stay summary</p>
          <h2>${escapeHtml(data.name)}</h2>
          <p>${escapeHtml(data.description)}</p>
          <dl class="detail-list">
            <div><dt>Dates</dt><dd>${escapeHtml(formatDate(data.checkIn))} to ${escapeHtml(formatDate(data.checkOut))}</dd></div>
            <div><dt>Nights</dt><dd>${data.nights}</dd></div>
            <div><dt>Guests</dt><dd>${data.guests}</dd></div>
            <div><dt>Rate</dt><dd>${formatCurrency(data.price)} / night</dd></div>
            <div><dt>Total</dt><dd>${formatCurrency(data.totalPrice)}</dd></div>
            <div><dt>Status</dt><dd>${data.availableCount} left</dd></div>
          </dl>
          <p class="summary-note">Bookings are stored in the database and tied to your account.</p>
        </article>
      `;

      form.elements.namedItem("guestName").value = session.user.fullName || "";
      form.elements.namedItem("guestEmail").value = session.user.email || "";
      form.elements.namedItem("guestPhone").value = session.user.phone || "";

      form.addEventListener("submit", async function (event) {
        event.preventDefault();
        message.textContent = "";

        try {
          const result = await api("/api/bookings", {
            method: "POST",
            body: {
              roomId: Number(params.roomId),
              checkIn: params.checkIn,
              checkOut: params.checkOut,
              guests: Number(params.guests),
              guestName: form.elements.namedItem("guestName").value.trim(),
              guestEmail: form.elements.namedItem("guestEmail").value.trim(),
              guestPhone: form.elements.namedItem("guestPhone").value.trim(),
              comments: form.elements.namedItem("comments").value.trim(),
            },
          });

          navigate("confirmation.html", { bookingId: result.bookingId });
        } catch (error) {
          message.textContent = error.message;
        }
      });
    } catch (error) {
      summary.innerHTML = `<article class="empty-state"><h3>Booking unavailable</h3><p>${escapeHtml(error.message)}</p><a class="button button--ghost" href="rooms.html">Back to rooms</a></article>`;
      form.classList.add("is-hidden");
    }
  }

  async function renderConfirmation() {
    const params = parseQuery();
    const target = $("#confirmationContent");
    const side = $("#emailPreview");

    if (!params.bookingId) {
      target.innerHTML = `<article class="empty-state"><h3>No booking selected</h3><p>Use a booking confirmation link or complete a reservation first.</p></article>`;
      return;
    }

    try {
      const booking = await api(`/api/bookings/${encodeURIComponent(params.bookingId)}`);
      target.innerHTML = `
        <article class="confirmation-card">
          <div class="confirmation-card__status">
            <span class="status-chip status-chip--success">${escapeHtml(booking.status)}</span>
            <p class="eyebrow">Reservation ID</p>
            <h2>${escapeHtml(booking.id)}</h2>
          </div>
          <dl class="detail-list">
            <div><dt>Guest</dt><dd>${escapeHtml(booking.guestName)}</dd></div>
            <div><dt>Room</dt><dd>${escapeHtml(booking.roomName)}</dd></div>
            <div><dt>Dates</dt><dd>${escapeHtml(formatDate(booking.checkIn))} to ${escapeHtml(formatDate(booking.checkOut))}</dd></div>
            <div><dt>Guests</dt><dd>${booking.guests}</dd></div>
            <div><dt>Total</dt><dd>${formatCurrency(booking.totalPrice)}</dd></div>
          </dl>
        </article>
      `;
      side.innerHTML = `
        <article class="email-card">
          <div class="email-card__head">
            <div>
              <p class="eyebrow">Stored booking</p>
              <h3>Reservation saved successfully</h3>
            </div>
            <span class="status-chip">Database-backed</span>
          </div>
          <p class="meta-line">You can review or cancel this booking later from My Bookings.</p>
          <pre>Room: ${escapeHtml(booking.roomName)}
Dates: ${escapeHtml(formatDate(booking.checkIn))} to ${escapeHtml(formatDate(booking.checkOut))}
Guest: ${escapeHtml(booking.guestName)}
Email: ${escapeHtml(booking.guestEmail)}
Status: ${escapeHtml(booking.status)}</pre>
        </article>
      `;
    } catch (error) {
      target.innerHTML = `<article class="empty-state"><h3>Booking not available</h3><p>${escapeHtml(error.message)}</p></article>`;
    }
  }

  async function renderLogin(session) {
    const form = $("#loginForm");
    const message = $("#loginMessage");
    const params = parseQuery();

    if (session.authenticated) {
      navigate(params.returnTo || "my-bookings.html");
      return;
    }

    form.addEventListener("submit", async function (event) {
      event.preventDefault();
      message.textContent = "";

      try {
        await api("/api/login", {
          method: "POST",
          body: {
            email: form.elements.namedItem("email").value.trim(),
            password: form.elements.namedItem("password").value,
          },
        });

        navigate(params.returnTo || "my-bookings.html");
      } catch (error) {
        message.textContent = error.message;
      }
    });
  }

  async function renderRegister(session) {
    const form = $("#registerForm");
    const message = $("#registerMessage");
    const params = parseQuery();

    if (session.authenticated) {
      navigate(params.returnTo || "my-bookings.html");
      return;
    }

    form.addEventListener("submit", async function (event) {
      event.preventDefault();
      message.textContent = "";

      const password = form.elements.namedItem("password").value;
      const confirm = form.elements.namedItem("confirmPassword").value;

      if (password !== confirm) {
        message.textContent = "Passwords do not match.";
        return;
      }

      try {
        await api("/api/register", {
          method: "POST",
          body: {
            fullName: form.elements.namedItem("fullName").value.trim(),
            email: form.elements.namedItem("email").value.trim(),
            phone: form.elements.namedItem("phone").value.trim(),
            password: password,
          },
        });

        navigate(params.returnTo || "my-bookings.html");
      } catch (error) {
        message.textContent = error.message;
      }
    });
  }

  async function renderMyBookings(session) {
    const target = $("#myBookingsList");

    if (!session.authenticated) {
      target.innerHTML = `
        <article class="empty-state">
          <h3>Sign in to view bookings</h3>
          <p>Your reservations are tied to your account in the database.</p>
          <div class="card-actions">
            <a class="button" href="${escapeHtml(loginHref())}">Login</a>
            <a class="button button--ghost" href="${escapeHtml(registerHref())}">Register</a>
          </div>
        </article>
      `;
      return;
    }

    const data = await api("/api/bookings/me");
    if (!data.bookings.length) {
      target.innerHTML = `<article class="empty-state"><h3>No bookings yet</h3><p>Once you book a room, it will appear here.</p><a class="button" href="index.html">Start a booking</a></article>`;
      return;
    }

    target.innerHTML = data.bookings
      .map(function (booking) {
        return `
          <article class="booking-row">
            <div>
              <p class="booking-row__id">${escapeHtml(booking.id)}</p>
              <p>${escapeHtml(booking.roomName)} · ${escapeHtml(booking.guestName)}</p>
            </div>
            <div>
              <p>${escapeHtml(formatDate(booking.checkIn))} to ${escapeHtml(formatDate(booking.checkOut))}</p>
              <p>${booking.guests} guest${booking.guests === 1 ? "" : "s"} · ${formatCurrency(booking.totalPrice)}</p>
            </div>
            <div>
              <span class="status-chip ${booking.status === "confirmed" ? "status-chip--success" : "status-chip--muted"}">${escapeHtml(booking.status)}</span>
            </div>
            <div class="booking-row__actions">
              <button class="button button--ghost" type="button" data-cancel-booking="${escapeHtml(booking.id)}" ${booking.status !== "confirmed" ? "disabled" : ""}>Cancel</button>
            </div>
          </article>
        `;
      })
      .join("");

    $all("[data-cancel-booking]", target).forEach(function (button) {
      button.addEventListener("click", async function () {
        await api(`/api/bookings/${encodeURIComponent(button.getAttribute("data-cancel-booking"))}/cancel`, { method: "POST" });
        renderMyBookings(session);
      });
    });
  }

  async function renderAdmin(session) {
    const target = $("#adminContent");

    if (!session.authenticated) {
      target.innerHTML = `
        <article class="empty-state">
          <h3>Admin sign-in required</h3>
          <p>Use the seeded admin account to manage rooms and recent bookings.</p>
          <a class="button" href="${escapeHtml(loginHref())}">Login</a>
        </article>
      `;
      return;
    }

    if (session.user.role !== "admin") {
      target.innerHTML = `<article class="empty-state"><h3>Access denied</h3><p>Your account is not an admin account.</p></article>`;
      return;
    }

    const data = await api("/api/admin/overview");
    const roomsHtml = data.rooms
      .map(function (room) {
        return `
          <article class="admin-card">
            <div class="admin-card__head">
              <div>
                <p class="eyebrow">Capacity ${room.capacity} · Inventory ${room.inventory}</p>
                <h3>${escapeHtml(room.name)}</h3>
              </div>
              <button class="button button--ghost" type="button" data-edit-room="${room.id}">Edit</button>
            </div>
            <p>${escapeHtml(room.description)}</p>
            <div class="tag-row">${room.amenities.map(function (item) { return `<span class="tag">${escapeHtml(item)}</span>`; }).join("")}</div>
            <p class="meta-line">${formatCurrency(room.price)} per night</p>
          </article>
        `;
      })
      .join("");

    const bookingsHtml = data.bookings.length
      ? data.bookings
          .map(function (booking) {
            return `
              <article class="booking-row">
                <div>
                  <p class="booking-row__id">${escapeHtml(booking.id)}</p>
                  <p>${escapeHtml(booking.roomName)} · ${escapeHtml(booking.guestName)}</p>
                </div>
                <div>
                  <p>${escapeHtml(formatDate(booking.checkIn))} to ${escapeHtml(formatDate(booking.checkOut))}</p>
                  <p>${booking.guests} guest${booking.guests === 1 ? "" : "s"} · ${formatCurrency(booking.totalPrice)}</p>
                </div>
                <div><span class="status-chip ${booking.status === "confirmed" ? "status-chip--success" : "status-chip--muted"}">${escapeHtml(booking.status)}</span></div>
                <div class="booking-row__actions">
                  <button class="button button--ghost" type="button" data-cancel-booking="${escapeHtml(booking.id)}" ${booking.status !== "confirmed" ? "disabled" : ""}>Cancel</button>
                </div>
              </article>
            `;
          })
          .join("")
      : `<article class="empty-state"><h3>No bookings yet</h3><p>Customer reservations will appear here.</p></article>`;

    target.innerHTML = `
      <div class="admin-layout">
        <section class="panel">
          <div class="panel-heading">
            <div>
              <p class="eyebrow" style="color: var(--teal);">Room catalog</p>
              <h2>Add or edit room types.</h2>
            </div>
            <p class="inline-note">Changes are saved directly to SQLite.</p>
          </div>
          <form id="roomForm" class="room-form">
            <input name="id" type="hidden">
            <div class="field"><label for="roomName">Room name</label><input id="roomName" name="name" type="text" required></div>
            <div class="field"><label for="roomSlug">Slug</label><input id="roomSlug" name="slug" type="text" placeholder="standard-king"></div>
            <div class="field"><label for="roomDescription">Description</label><textarea id="roomDescription" name="description" required></textarea></div>
            <div class="grid-two">
              <div class="field"><label for="roomCapacity">Capacity</label><input id="roomCapacity" name="capacity" type="number" min="1" required></div>
              <div class="field"><label for="roomPrice">Price per night</label><input id="roomPrice" name="price" type="number" min="1" required></div>
            </div>
            <div class="grid-two">
              <div class="field"><label for="roomInventory">Inventory</label><input id="roomInventory" name="inventory" type="number" min="1" required></div>
              <div class="field"><label for="roomAccent">Accent</label><select id="roomAccent" name="accent"><option value="sea">Sea</option><option value="dune">Dune</option><option value="sunset">Sunset</option></select></div>
            </div>
            <div class="field"><label for="roomAmenities">Amenities</label><input id="roomAmenities" name="amenities" type="text" placeholder="Wi-Fi, Balcony, Desk" required></div>
            <div class="panel-actions">
              <button class="button" type="submit">Save room</button>
              <button class="button button--ghost" type="reset">Clear form</button>
            </div>
          </form>
          <p class="notice" id="roomFormMessage" aria-live="polite"></p>
        </section>
        <section class="section-stack">
          <section class="panel">
            <div class="section-heading"><div><p class="eyebrow" style="color: var(--teal);">Current rooms</p><h2>Active catalog</h2></div></div>
            <div class="room-management" id="roomManagementList">${roomsHtml}</div>
          </section>
          <section class="panel">
            <div class="section-heading"><div><p class="eyebrow" style="color: var(--teal);">Recent bookings</p><h2>Last reservations</h2></div></div>
            <div class="booking-list" id="bookingList">${bookingsHtml}</div>
          </section>
        </section>
      </div>
    `;

    const roomForm = $("#roomForm", target);
    const roomFormMessage = $("#roomFormMessage", target);

    $all("[data-edit-room]", target).forEach(function (button) {
      button.addEventListener("click", function () {
        const room = data.rooms.find(function (item) {
          return String(item.id) === button.getAttribute("data-edit-room");
        });
        if (!room) {
          return;
        }

        roomForm.elements.namedItem("id").value = room.id;
        roomForm.elements.namedItem("name").value = room.name;
        roomForm.elements.namedItem("slug").value = room.slug;
        roomForm.elements.namedItem("description").value = room.description;
        roomForm.elements.namedItem("capacity").value = room.capacity;
        roomForm.elements.namedItem("price").value = room.price;
        roomForm.elements.namedItem("inventory").value = room.inventory;
        roomForm.elements.namedItem("accent").value = room.accent;
        roomForm.elements.namedItem("amenities").value = room.amenities.join(", ");
        roomFormMessage.textContent = `Editing ${room.name}.`;
      });
    });

    $all("[data-cancel-booking]", target).forEach(function (button) {
      button.addEventListener("click", async function () {
        await api(`/api/bookings/${encodeURIComponent(button.getAttribute("data-cancel-booking"))}/cancel`, { method: "POST" });
        renderAdmin(session);
      });
    });

    roomForm.addEventListener("submit", async function (event) {
      event.preventDefault();
      roomFormMessage.textContent = "";

      try {
        await api("/api/admin/rooms", {
          method: "POST",
          body: {
            id: roomForm.elements.namedItem("id").value ? Number(roomForm.elements.namedItem("id").value) : null,
            slug: roomForm.elements.namedItem("slug").value.trim(),
            name: roomForm.elements.namedItem("name").value.trim(),
            description: roomForm.elements.namedItem("description").value.trim(),
            capacity: Number(roomForm.elements.namedItem("capacity").value),
            price: Number(roomForm.elements.namedItem("price").value),
            inventory: Number(roomForm.elements.namedItem("inventory").value),
            accent: roomForm.elements.namedItem("accent").value,
            amenities: roomForm.elements.namedItem("amenities").value.split(",").map(function (item) { return item.trim(); }).filter(Boolean),
          },
        });

        renderAdmin(session);
      } catch (error) {
        roomFormMessage.textContent = error.message;
      }
    });
  }

  async function init() {
    const page = document.body.getAttribute("data-page");
    setChrome();
    setActiveNav(page);

    let session = { authenticated: false, user: null };
    try {
      session = await api("/api/session");
    } catch (error) {
      session = { authenticated: false, user: null };
    }

    bindAuthChrome(session);

    if (page === "home") {
      renderHome(session);
      return;
    }
    if (page === "rooms") {
      await renderRooms();
      return;
    }
    if (page === "booking") {
      await renderBooking(session);
      return;
    }
    if (page === "confirmation") {
      await renderConfirmation();
      return;
    }
    if (page === "login") {
      await renderLogin(session);
      return;
    }
    if (page === "register") {
      await renderRegister(session);
      return;
    }
    if (page === "my-bookings") {
      await renderMyBookings(session);
      return;
    }
    if (page === "admin") {
      await renderAdmin(session);
    }
  }

  document.addEventListener("DOMContentLoaded", function () {
    init().catch(function (error) {
      const target = $("#appError");
      if (target) {
        target.textContent = error.message;
      }
    });
  });
})();
