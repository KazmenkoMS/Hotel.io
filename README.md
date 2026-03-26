# Legend Harbor Hotel Booking App

This version is a simple full-stack app built from the hotel-booking brief. It now includes:

- Customer registration and login
- SQLite-backed users, sessions, rooms, and bookings
- Home/search page with live availability
- Booking flow tied to a customer account
- Confirmation page backed by the stored booking record
- Customer "My Bookings" page with cancellation
- Admin dashboard for room management and recent bookings

## Run the app

1. Open PowerShell in the project folder.
2. Start the server:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\server.ps1
```

3. Open [http://127.0.0.1:8080](http://127.0.0.1:8080) in your browser.

## Admin account

- Email: `manager@legendharbor.demo`
- Password: `harbor2026`

## Notes

- The SQLite database file is created at `data/hotelbooking.db`.
- Static files are served by `server.ps1`.
- Room, booking, and account data persist in SQLite between runs.
