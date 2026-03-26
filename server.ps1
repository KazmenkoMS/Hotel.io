param(
  [int]$Port = 8080
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Web
Add-Type -AssemblyName System.Security

$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$DataDir = Join-Path $Root "data"
$DbPath = Join-Path $DataDir "hotelbooking.db"
$SqlitePath = Join-Path $Root "tools\sqlite\sqlite3.exe"

if (-not (Test-Path $SqlitePath)) {
  throw "SQLite binary not found at $SqlitePath. The tools folder must contain sqlite3.exe."
}

New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

$Hotel = @{
  name = "Legend Harbor Hotel"
  location = "St. Petersburg, Russia"
  description = "A boutique waterfront stay with a calm booking flow, warm interiors, and room types designed for short city breaks and focused work trips."
  contactEmail = "reservations@legendharbor.demo"
  contactPhone = "+7 (812) 555-01-24"
}

function Escape-SqlString {
  param([AllowNull()][string]$Value)

  if ($null -eq $Value) {
    return "NULL"
  }

  return "'" + $Value.Replace("'", "''") + "'"
}

function Invoke-SqliteRaw {
  param(
    [string[]]$Arguments
  )

  $output = & $SqlitePath @Arguments 2>&1
  if ($LASTEXITCODE -ne 0) {
    throw ($output -join [Environment]::NewLine)
  }

  return $output
}

function Invoke-SqliteNonQuery {
  param([string]$Sql)

  Invoke-SqliteRaw -Arguments @($DbPath, $Sql) | Out-Null
}

function Invoke-SqliteScalar {
  param([string]$Sql)

  $output = Invoke-SqliteRaw -Arguments @($DbPath, $Sql)
  if ($null -eq $output) {
    return ""
  }

  return ($output | Out-String).Trim()
}

function Invoke-SqliteJson {
  param([string]$Sql)

  $output = Invoke-SqliteRaw -Arguments @("-json", $DbPath, $Sql)
  $json = ($output | Out-String).Trim()

  if ([string]::IsNullOrWhiteSpace($json)) {
    return @()
  }

  $parsed = $json | ConvertFrom-Json
  if ($parsed -is [System.Array]) {
    return $parsed
  }

  return @($parsed)
}

function New-PasswordHash {
  param([string]$Password)

  $salt = New-Object byte[] 16
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($salt)
  $iterations = 120000
  $derive = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, $iterations, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
  $hash = $derive.GetBytes(32)
  return "$iterations.$([Convert]::ToBase64String($salt)).$([Convert]::ToBase64String($hash))"
}

function Test-PasswordHash {
  param(
    [string]$Password,
    [string]$StoredHash
  )

  if ([string]::IsNullOrWhiteSpace($StoredHash)) {
    return $false
  }

  $parts = $StoredHash.Split(".")
  if ($parts.Count -ne 3) {
    return $false
  }

  $iterations = [int]$parts[0]
  $salt = [Convert]::FromBase64String($parts[1])
  $expected = [Convert]::FromBase64String($parts[2])
  $derive = New-Object System.Security.Cryptography.Rfc2898DeriveBytes($Password, $salt, $iterations, [System.Security.Cryptography.HashAlgorithmName]::SHA256)
  $actual = $derive.GetBytes($expected.Length)

  if ($actual.Length -ne $expected.Length) {
    return $false
  }

  $diff = 0
  for ($i = 0; $i -lt $actual.Length; $i++) {
    $diff = $diff -bor ($actual[$i] -bxor $expected[$i])
  }

  return $diff -eq 0
}

function New-SessionId {
  $bytes = New-Object byte[] 32
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  return [Convert]::ToBase64String($bytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
}

function Get-NowIso {
  return [DateTime]::UtcNow.ToString("o")
}

function Add-DaysIso {
  param([int]$Days)
  return [DateTime]::UtcNow.AddDays($Days).ToString("o")
}

function Parse-DateValue {
  param([string]$Value)
  return [DateTime]::ParseExact($Value, "yyyy-MM-dd", [Globalization.CultureInfo]::InvariantCulture)
}

function Get-Nights {
  param(
    [string]$CheckIn,
    [string]$CheckOut
  )

  $start = Parse-DateValue $CheckIn
  $end = Parse-DateValue $CheckOut
  return [int](New-TimeSpan -Start $start -End $end).Days
}

function Get-TodayDate {
  return [DateTime]::UtcNow.ToString("yyyy-MM-dd")
}

function Initialize-Database {
  $schema = @"
PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS users (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  full_name TEXT NOT NULL,
  email TEXT NOT NULL UNIQUE,
  phone TEXT NOT NULL,
  password_hash TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'customer',
  created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
  id TEXT PRIMARY KEY,
  user_id INTEGER NOT NULL,
  created_at TEXT NOT NULL,
  expires_at TEXT NOT NULL,
  FOREIGN KEY (user_id) REFERENCES users(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS rooms (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  slug TEXT NOT NULL UNIQUE,
  name TEXT NOT NULL,
  description TEXT NOT NULL,
  capacity INTEGER NOT NULL,
  price INTEGER NOT NULL,
  inventory INTEGER NOT NULL,
  amenities TEXT NOT NULL,
  accent TEXT NOT NULL DEFAULT 'sea',
  active INTEGER NOT NULL DEFAULT 1
);

CREATE TABLE IF NOT EXISTS bookings (
  id TEXT PRIMARY KEY,
  user_id INTEGER NOT NULL,
  room_id INTEGER NOT NULL,
  check_in TEXT NOT NULL,
  check_out TEXT NOT NULL,
  guests INTEGER NOT NULL,
  guest_name TEXT NOT NULL,
  guest_email TEXT NOT NULL,
  guest_phone TEXT NOT NULL,
  comments TEXT,
  total_price INTEGER NOT NULL,
  status TEXT NOT NULL DEFAULT 'confirmed',
  created_at TEXT NOT NULL,
  FOREIGN KEY (user_id) REFERENCES users(id),
  FOREIGN KEY (room_id) REFERENCES rooms(id)
);
"@

  Invoke-SqliteNonQuery $schema

  $roomCount = [int](Invoke-SqliteScalar "SELECT COUNT(*) FROM rooms;")
  if ($roomCount -eq 0) {
    $roomSeed = @"
INSERT INTO rooms (slug, name, description, capacity, price, inventory, amenities, accent) VALUES
('standard-king', 'Standard King', 'A quiet, light-filled room with a king bed, compact sitting area, and everything needed for a smooth city stay.', 2, 8200, 6, 'King bed|Rain shower|Fast Wi-Fi|Breakfast nook', 'sea'),
('deluxe-suite', 'Deluxe Suite', 'A more spacious suite with a balcony, wide desk, and a lounge corner for longer stays or relaxed evenings.', 3, 11600, 4, 'Balcony|Workspace|Espresso set|Late checkout', 'dune'),
('family-loft', 'Family Loft', 'A flexible two-zone layout with extra sleeping space and river-facing windows for small groups or families.', 4, 14800, 3, 'Two-zone layout|Sofa bed|River view|Mini fridge', 'sunset');
"@
    Invoke-SqliteNonQuery $roomSeed
  }

  $adminEmail = "manager@legendharbor.demo"
  $adminExists = [int](Invoke-SqliteScalar "SELECT COUNT(*) FROM users WHERE email = $(Escape-SqlString $adminEmail);")
  if ($adminExists -eq 0) {
    $adminHash = New-PasswordHash "harbor2026"
    $adminSql = @"
INSERT INTO users (full_name, email, phone, password_hash, role, created_at)
VALUES (
  'Hotel Manager',
  $(Escape-SqlString $adminEmail),
  '+7 (812) 555-01-24',
  $(Escape-SqlString $adminHash),
  'admin',
  $(Escape-SqlString (Get-NowIso))
);
"@
    Invoke-SqliteNonQuery $adminSql
  }

  Invoke-SqliteNonQuery "DELETE FROM sessions WHERE expires_at <= $(Escape-SqlString (Get-NowIso));"
}

function Get-Cookies {
  param([hashtable]$Headers)

  $result = @{}
  $cookieHeader = $Headers["Cookie"]
  if ([string]::IsNullOrWhiteSpace($cookieHeader)) {
    return $result
  }

  foreach ($pair in $cookieHeader.Split(";")) {
    $parts = $pair.Split("=", 2)
    if ($parts.Count -eq 2) {
      $result[$parts[0].Trim()] = $parts[1].Trim()
    }
  }

  return $result
}

function Get-CurrentUser {
  param([hashtable]$Headers)

  $cookies = Get-Cookies $Headers
  $sessionId = $cookies["lh_session"]
  if ([string]::IsNullOrWhiteSpace($sessionId)) {
    return $null
  }

  $sql = @"
SELECT
  s.id AS session_id,
  s.expires_at,
  u.id,
  u.full_name,
  u.email,
  u.phone,
  u.role
FROM sessions s
JOIN users u ON u.id = s.user_id
WHERE s.id = $(Escape-SqlString $sessionId)
  AND s.expires_at > $(Escape-SqlString (Get-NowIso))
LIMIT 1;
"@

  $rows = Invoke-SqliteJson $sql
  if ($rows.Count -eq 0) {
    return $null
  }

  return $rows[0]
}

function New-ApiError {
  param(
    [int]$Status,
    [string]$Message
  )

  return @{
    status = $Status
    error = $Message
  }
}

function Parse-JsonBody {
  param([byte[]]$BodyBytes)

  if ($null -eq $BodyBytes -or $BodyBytes.Length -eq 0) {
    return @{}
  }

  $text = [Text.Encoding]::UTF8.GetString($BodyBytes)
  if ([string]::IsNullOrWhiteSpace($text)) {
    return @{}
  }

  return $text | ConvertFrom-Json
}

function Convert-RoomRow {
  param($Row)

  return @{
    id = [int]$Row.id
    slug = $Row.slug
    name = $Row.name
    description = $Row.description
    capacity = [int]$Row.capacity
    price = [int]$Row.price
    inventory = [int]$Row.inventory
    amenities = @($Row.amenities -split "\|" | Where-Object { $_ -ne "" })
    accent = $Row.accent
    availableCount = if ($null -ne $Row.available_count) { [int]$Row.available_count } else { $null }
  }
}

function Convert-BookingRow {
  param($Row)

  return @{
    id = $Row.id
    roomId = [int]$Row.room_id
    roomName = $Row.room_name
    checkIn = $Row.check_in
    checkOut = $Row.check_out
    guests = [int]$Row.guests
    guestName = $Row.guest_name
    guestEmail = $Row.guest_email
    guestPhone = $Row.guest_phone
    comments = $Row.comments
    totalPrice = [int]$Row.total_price
    status = $Row.status
    createdAt = $Row.created_at
    userId = if ($null -ne $Row.user_id) { [int]$Row.user_id } else { $null }
  }
}

function Get-AvailableRooms {
  param(
    [string]$CheckIn,
    [string]$CheckOut,
    [int]$Guests
  )

  $sql = @"
SELECT
  r.id,
  r.slug,
  r.name,
  r.description,
  r.capacity,
  r.price,
  r.inventory,
  r.amenities,
  r.accent,
  MAX(
    r.inventory - (
      SELECT COUNT(*)
      FROM bookings b
      WHERE b.room_id = r.id
        AND b.status = 'confirmed'
        AND b.check_in < $(Escape-SqlString $CheckOut)
        AND $(Escape-SqlString $CheckIn) < b.check_out
    ),
    0
  ) AS available_count
FROM rooms r
WHERE r.active = 1
  AND r.capacity >= $Guests
ORDER BY r.price ASC;
"@

  return (Invoke-SqliteJson $sql | ForEach-Object { Convert-RoomRow $_ })
}

function Get-BookingRowById {
  param([string]$BookingId)

  $sql = @"
SELECT
  b.*,
  r.name AS room_name
FROM bookings b
JOIN rooms r ON r.id = b.room_id
WHERE b.id = $(Escape-SqlString $BookingId)
LIMIT 1;
"@

  $rows = Invoke-SqliteJson $sql
  if ($rows.Count -eq 0) {
    return $null
  }

  return $rows[0]
}

function New-ReservationId {
  return "LH-" + [DateTime]::UtcNow.ToString("yyyyMMdd") + "-" + (Get-Random -Minimum 1000 -Maximum 9999)
}

function Send-Response {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [int]$StatusCode,
    [string]$ContentType,
    [byte[]]$BodyBytes,
    [string[]]$Headers = @()
  )

  $statusText = switch ($StatusCode) {
    200 { "OK" }
    201 { "Created" }
    204 { "No Content" }
    400 { "Bad Request" }
    401 { "Unauthorized" }
    403 { "Forbidden" }
    404 { "Not Found" }
    409 { "Conflict" }
    500 { "Internal Server Error" }
    default { "OK" }
  }

  if ($null -eq $BodyBytes) {
    $BodyBytes = [byte[]]@()
  }

  $builder = New-Object System.Text.StringBuilder
  [void]$builder.Append("HTTP/1.1 $StatusCode $statusText`r`n")
  [void]$builder.Append("Date: $([DateTime]::UtcNow.ToString('R'))`r`n")
  [void]$builder.Append("Server: LegendHarborPS/1.0`r`n")
  [void]$builder.Append("Connection: close`r`n")
  [void]$builder.Append("Content-Type: $ContentType`r`n")
  [void]$builder.Append("Content-Length: $($BodyBytes.Length)`r`n")

  foreach ($header in $Headers) {
    [void]$builder.Append("$header`r`n")
  }

  [void]$builder.Append("`r`n")

  $headerBytes = [Text.Encoding]::ASCII.GetBytes($builder.ToString())
  $Stream.Write($headerBytes, 0, $headerBytes.Length)
  if ($BodyBytes.Length -gt 0) {
    $Stream.Write($BodyBytes, 0, $BodyBytes.Length)
  }
}

function Send-Json {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [int]$StatusCode,
    $Payload,
    [string[]]$Headers = @()
  )

  $json = if ($null -eq $Payload) { "null" } else { $Payload | ConvertTo-Json -Depth 12 }
  $bytes = [Text.Encoding]::UTF8.GetBytes($json)
  Send-Response -Stream $Stream -StatusCode $StatusCode -ContentType "application/json; charset=utf-8" -BodyBytes $bytes -Headers $Headers
}

function Send-Text {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [int]$StatusCode,
    [string]$Text,
    [string]$ContentType = "text/plain; charset=utf-8"
  )

  $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
  Send-Response -Stream $Stream -StatusCode $StatusCode -ContentType $ContentType -BodyBytes $bytes
}

function Get-StaticContentType {
  param([string]$Path)

  switch ([IO.Path]::GetExtension($Path).ToLowerInvariant()) {
    ".html" { return "text/html; charset=utf-8" }
    ".css" { return "text/css; charset=utf-8" }
    ".js" { return "application/javascript; charset=utf-8" }
    ".json" { return "application/json; charset=utf-8" }
    ".png" { return "image/png" }
    ".jpg" { return "image/jpeg" }
    ".jpeg" { return "image/jpeg" }
    ".svg" { return "image/svg+xml" }
    ".ico" { return "image/x-icon" }
    default { return "application/octet-stream" }
  }
}

function Serve-StaticFile {
  param(
    [System.Net.Sockets.NetworkStream]$Stream,
    [string]$Path
  )

  $relative = if ($Path -eq "/") { "index.html" } else { $Path.TrimStart("/") }
  $decoded = [System.Web.HttpUtility]::UrlDecode($relative)
  if ($decoded -match "^(data|tools)(/|\\)" -or $decoded -in @("server.ps1", "README.md", "spec.txt")) {
    Send-Text -Stream $Stream -StatusCode 403 -Text "Forbidden"
    return
  }

  $fullPath = [IO.Path]::GetFullPath((Join-Path $Root ($decoded -replace "/", "\")))
  $rootPath = [IO.Path]::GetFullPath($Root)

  if (-not $fullPath.StartsWith($rootPath, [StringComparison]::OrdinalIgnoreCase)) {
    Send-Text -Stream $Stream -StatusCode 403 -Text "Forbidden"
    return
  }

  if (-not (Test-Path $fullPath -PathType Leaf)) {
    Send-Text -Stream $Stream -StatusCode 404 -Text "Not found"
    return
  }

  $bytes = [IO.File]::ReadAllBytes($fullPath)
  Send-Response -Stream $Stream -StatusCode 200 -ContentType (Get-StaticContentType $fullPath) -BodyBytes $bytes
}

function Read-Request {
  param([System.Net.Sockets.TcpClient]$Client)

  $stream = $Client.GetStream()
  $headerBytes = New-Object System.Collections.Generic.List[byte]

  while ($true) {
    $byte = $stream.ReadByte()
    if ($byte -lt 0) {
      break
    }

    $headerBytes.Add([byte]$byte)
    $count = $headerBytes.Count
    if ($count -ge 4 -and $headerBytes[$count - 4] -eq 13 -and $headerBytes[$count - 3] -eq 10 -and $headerBytes[$count - 2] -eq 13 -and $headerBytes[$count - 1] -eq 10) {
      break
    }
  }

  $headerText = [Text.Encoding]::ASCII.GetString($headerBytes.ToArray())
  $lines = $headerText -split "`r`n"
  $requestLine = $lines[0]
  if ([string]::IsNullOrWhiteSpace($requestLine)) {
    return $null
  }

  $headers = @{}
  foreach ($line in $lines[1..($lines.Length - 1)]) {
    if ([string]::IsNullOrWhiteSpace($line)) {
      continue
    }

    $parts = $line.Split(":", 2)
    if ($parts.Count -eq 2) {
      $headers[$parts[0].Trim()] = $parts[1].Trim()
    }
  }

  $requestParts = $requestLine.Split(" ")
  $method = $requestParts[0]
  $target = $requestParts[1]
  $uri = if ($target.StartsWith("http://") -or $target.StartsWith("https://")) {
    [Uri]$target
  } else {
    [Uri]("http://localhost" + $target)
  }
  $contentLength = if ($headers.ContainsKey("Content-Length")) { [int]$headers["Content-Length"] } else { 0 }
  $bodyBytes = New-Object byte[] $contentLength
  $read = 0

  while ($read -lt $contentLength) {
    $chunk = $stream.Read($bodyBytes, $read, $contentLength - $read)
    if ($chunk -le 0) {
      break
    }
    $read += $chunk
  }

  return @{
    Method = $method
    Target = $target
    Uri = $uri
    Path = $uri.AbsolutePath
    Headers = $headers
    BodyBytes = $bodyBytes
    Stream = $stream
  }
}

function Handle-Session {
  param($Request)

  $user = Get-CurrentUser $Request.Headers
  if ($null -eq $user) {
    return @{
      status = 200
      body = @{
        authenticated = $false
        user = $null
        hotel = $Hotel
      }
    }
  }

  return @{
    status = 200
    body = @{
      authenticated = $true
      user = @{
        id = [int]$user.id
        fullName = $user.full_name
        email = $user.email
        phone = $user.phone
        role = $user.role
      }
      hotel = $Hotel
    }
  }
}

function Handle-Register {
  param($Request)

  $body = Parse-JsonBody $Request.BodyBytes
  $fullName = [string]$body.fullName
  $email = ([string]$body.email).Trim().ToLowerInvariant()
  $phone = [string]$body.phone
  $password = [string]$body.password

  if ($fullName.Trim().Length -lt 3) { return (New-ApiError 400 "Enter a full name.") }
  if ($email.Length -lt 5 -or -not $email.Contains("@")) { return (New-ApiError 400 "Enter a valid email address.") }
  if ($phone.Trim().Length -lt 5) { return (New-ApiError 400 "Enter a valid phone number.") }
  if ($password.Length -lt 8) { return (New-ApiError 400 "Password must be at least 8 characters.") }

  $exists = [int](Invoke-SqliteScalar "SELECT COUNT(*) FROM users WHERE email = $(Escape-SqlString $email);")
  if ($exists -gt 0) { return (New-ApiError 409 "An account with that email already exists.") }

  $hash = New-PasswordHash $password
  $insertSql = @"
INSERT INTO users (full_name, email, phone, password_hash, role, created_at)
VALUES (
  $(Escape-SqlString $fullName.Trim()),
  $(Escape-SqlString $email),
  $(Escape-SqlString $phone.Trim()),
  $(Escape-SqlString $hash),
  'customer',
  $(Escape-SqlString (Get-NowIso))
);
SELECT last_insert_rowid();
"@
  $userId = [int](Invoke-SqliteScalar $insertSql)
  $sessionId = New-SessionId
  $expiresAt = Add-DaysIso 7

  $sessionSql = @"
INSERT INTO sessions (id, user_id, created_at, expires_at)
VALUES (
  $(Escape-SqlString $sessionId),
  $userId,
  $(Escape-SqlString (Get-NowIso)),
  $(Escape-SqlString $expiresAt)
);
"@
  Invoke-SqliteNonQuery $sessionSql

  return @{
    status = 201
    headers = @("Set-Cookie: lh_session=$sessionId; Path=/; HttpOnly; SameSite=Lax")
    body = @{
      ok = $true
      user = @{
        id = $userId
        fullName = $fullName.Trim()
        email = $email
        phone = $phone.Trim()
        role = "customer"
      }
    }
  }
}

function Handle-Login {
  param($Request)

  $body = Parse-JsonBody $Request.BodyBytes
  $email = ([string]$body.email).Trim().ToLowerInvariant()
  $password = [string]$body.password

  $sql = @"
SELECT id, full_name, email, phone, role, password_hash
FROM users
WHERE email = $(Escape-SqlString $email)
LIMIT 1;
"@
  $rows = Invoke-SqliteJson $sql
  if ($rows.Count -eq 0 -or -not (Test-PasswordHash -Password $password -StoredHash $rows[0].password_hash)) {
    return (New-ApiError 401 "Incorrect email or password.")
  }

  $user = $rows[0]
  $sessionId = New-SessionId
  $expiresAt = Add-DaysIso 7
  $sessionSql = @"
INSERT INTO sessions (id, user_id, created_at, expires_at)
VALUES (
  $(Escape-SqlString $sessionId),
  $($user.id),
  $(Escape-SqlString (Get-NowIso)),
  $(Escape-SqlString $expiresAt)
);
"@
  Invoke-SqliteNonQuery $sessionSql

  return @{
    status = 200
    headers = @("Set-Cookie: lh_session=$sessionId; Path=/; HttpOnly; SameSite=Lax")
    body = @{
      ok = $true
      user = @{
        id = [int]$user.id
        fullName = $user.full_name
        email = $user.email
        phone = $user.phone
        role = $user.role
      }
    }
  }
}

function Handle-Logout {
  param($Request)

  $cookies = Get-Cookies $Request.Headers
  if ($cookies.ContainsKey("lh_session")) {
    Invoke-SqliteNonQuery "DELETE FROM sessions WHERE id = $(Escape-SqlString $cookies["lh_session"]);"
  }

  return @{
    status = 200
    headers = @("Set-Cookie: lh_session=deleted; Path=/; HttpOnly; SameSite=Lax; Expires=Thu, 01 Jan 1970 00:00:00 GMT")
    body = @{ ok = $true }
  }
}

function Handle-Rooms {
  param($Request)

  $query = [System.Web.HttpUtility]::ParseQueryString($Request.Uri.Query)
  $checkIn = [string]$query["checkIn"]
  $checkOut = [string]$query["checkOut"]
  $guests = [int]$query["guests"]

  if ([string]::IsNullOrWhiteSpace($checkIn) -or [string]::IsNullOrWhiteSpace($checkOut) -or $guests -lt 1) {
    return (New-ApiError 400 "Provide check-in, check-out, and guests.")
  }

  try {
    $nights = Get-Nights -CheckIn $checkIn -CheckOut $checkOut
  } catch {
    return (New-ApiError 400 "Use dates in YYYY-MM-DD format.")
  }

  if ($checkIn -lt (Get-TodayDate)) { return (New-ApiError 400 "Check-in cannot be in the past.") }
  if ($nights -le 0) { return (New-ApiError 400 "Check-out must be later than check-in.") }

  $rooms = Get-AvailableRooms -CheckIn $checkIn -CheckOut $checkOut -Guests $guests | ForEach-Object {
    $_.totalPrice = $_.price * $nights
    $_
  }

  return @{
    status = 200
    body = @{
      checkIn = $checkIn
      checkOut = $checkOut
      guests = $guests
      nights = $nights
      rooms = $rooms
    }
  }
}

function Handle-BookingContext {
  param(
    $Request,
    [int]$RoomId
  )

  $query = [System.Web.HttpUtility]::ParseQueryString($Request.Uri.Query)
  $checkIn = [string]$query["checkIn"]
  $checkOut = [string]$query["checkOut"]
  $guests = [int]$query["guests"]

  if ([string]::IsNullOrWhiteSpace($checkIn) -or [string]::IsNullOrWhiteSpace($checkOut) -or $guests -lt 1) {
    return (New-ApiError 400 "Provide valid search details.")
  }

  try {
    $nights = Get-Nights -CheckIn $checkIn -CheckOut $checkOut
  } catch {
    return (New-ApiError 400 "Use dates in YYYY-MM-DD format.")
  }

  if ($nights -le 0) {
    return (New-ApiError 400 "Check-out must be later than check-in.")
  }

  $rooms = Get-AvailableRooms -CheckIn $checkIn -CheckOut $checkOut -Guests $guests
  $room = $rooms | Where-Object { $_.id -eq $RoomId } | Select-Object -First 1
  if ($null -eq $room) { return (New-ApiError 404 "Room not found for the selected criteria.") }

  $room.totalPrice = $room.price * $nights
  $room.nights = $nights
  $room.checkIn = $checkIn
  $room.checkOut = $checkOut
  $room.guests = $guests

  return @{
    status = 200
    body = $room
  }
}

function Handle-CreateBooking {
  param($Request)

  $currentUser = Get-CurrentUser $Request.Headers
  if ($null -eq $currentUser) { return (New-ApiError 401 "Please sign in before booking.") }

  $body = Parse-JsonBody $Request.BodyBytes
  $roomId = [int]$body.roomId
  $checkIn = [string]$body.checkIn
  $checkOut = [string]$body.checkOut
  $guests = [int]$body.guests
  $guestName = [string]$body.guestName
  $guestEmail = ([string]$body.guestEmail).Trim().ToLowerInvariant()
  $guestPhone = [string]$body.guestPhone
  $comments = [string]$body.comments

  if ($roomId -lt 1) { return (New-ApiError 400 "Select a room.") }
  if ($guestName.Trim().Length -lt 3) { return (New-ApiError 400 "Enter the guest's full name.") }
  if ($guestEmail.Length -lt 5 -or -not $guestEmail.Contains("@")) { return (New-ApiError 400 "Enter a valid email address.") }
  if ($guestPhone.Trim().Length -lt 5) { return (New-ApiError 400 "Enter a valid phone number.") }

  try {
    $nights = Get-Nights -CheckIn $checkIn -CheckOut $checkOut
  } catch {
    return (New-ApiError 400 "Use dates in YYYY-MM-DD format.")
  }

  if ($nights -le 0) { return (New-ApiError 400 "Check-out must be later than check-in.") }

  $roomContextUri = [Uri]("http://localhost/api/rooms/$($roomId)?checkIn=$checkIn&checkOut=$checkOut&guests=$guests")
  $roomContext = Handle-BookingContext -Request @{
    Uri = $roomContextUri
  } -RoomId $roomId

  if ($roomContext.error) { return $roomContext }
  if ([int]$roomContext.body.availableCount -lt 1) { return (New-ApiError 409 "This room is no longer available for the selected dates.") }

  $reservationId = New-ReservationId
  $totalPrice = [int]$roomContext.body.totalPrice
  $insertSql = @"
INSERT INTO bookings (
  id, user_id, room_id, check_in, check_out, guests, guest_name, guest_email, guest_phone, comments, total_price, status, created_at
) VALUES (
  $(Escape-SqlString $reservationId),
  $($currentUser.id),
  $roomId,
  $(Escape-SqlString $checkIn),
  $(Escape-SqlString $checkOut),
  $guests,
  $(Escape-SqlString $guestName.Trim()),
  $(Escape-SqlString $guestEmail),
  $(Escape-SqlString $guestPhone.Trim()),
  $(Escape-SqlString $comments.Trim()),
  $totalPrice,
  'confirmed',
  $(Escape-SqlString (Get-NowIso))
);
"@
  Invoke-SqliteNonQuery $insertSql

  return @{
    status = 201
    body = @{
      ok = $true
      bookingId = $reservationId
    }
  }
}

function Handle-GetBooking {
  param(
    $Request,
    [string]$BookingId
  )

  $currentUser = Get-CurrentUser $Request.Headers
  if ($null -eq $currentUser) { return (New-ApiError 401 "Please sign in.") }

  $row = Get-BookingRowById $BookingId
  if ($null -eq $row) { return (New-ApiError 404 "Booking not found.") }
  if ($currentUser.role -ne "admin" -and [int]$row.user_id -ne [int]$currentUser.id) {
    return (New-ApiError 403 "You do not have access to this booking.")
  }

  return @{
    status = 200
    body = (Convert-BookingRow $row)
  }
}

function Handle-MyBookings {
  param($Request)

  $currentUser = Get-CurrentUser $Request.Headers
  if ($null -eq $currentUser) { return (New-ApiError 401 "Please sign in.") }

  $sql = @"
SELECT
  b.*,
  r.name AS room_name
FROM bookings b
JOIN rooms r ON r.id = b.room_id
WHERE b.user_id = $($currentUser.id)
ORDER BY b.created_at DESC;
"@

  return @{
    status = 200
    body = @{
      bookings = @(Invoke-SqliteJson $sql | ForEach-Object { Convert-BookingRow $_ })
    }
  }
}

function Handle-CancelBooking {
  param(
    $Request,
    [string]$BookingId
  )

  $currentUser = Get-CurrentUser $Request.Headers
  if ($null -eq $currentUser) { return (New-ApiError 401 "Please sign in.") }

  $row = Get-BookingRowById $BookingId
  if ($null -eq $row) { return (New-ApiError 404 "Booking not found.") }
  if ($currentUser.role -ne "admin" -and [int]$row.user_id -ne [int]$currentUser.id) {
    return (New-ApiError 403 "You do not have access to cancel this booking.")
  }
  if ($row.status -ne "confirmed") { return (New-ApiError 409 "This booking is already cancelled.") }

  Invoke-SqliteNonQuery "UPDATE bookings SET status = 'cancelled' WHERE id = $(Escape-SqlString $BookingId);"

  return @{
    status = 200
    body = @{ ok = $true }
  }
}

function Require-Admin {
  param($Request)

  $currentUser = Get-CurrentUser $Request.Headers
  if ($null -eq $currentUser) { return (New-ApiError 401 "Please sign in.") }
  if ($currentUser.role -ne "admin") { return (New-ApiError 403 "Admin access required.") }
  return $currentUser
}

function Handle-AdminOverview {
  param($Request)

  $admin = Require-Admin $Request
  if ($admin.error) { return $admin }

  $rooms = Invoke-SqliteJson "SELECT * FROM rooms WHERE active = 1 ORDER BY price ASC;" | ForEach-Object { Convert-RoomRow $_ }
  $bookings = Invoke-SqliteJson @"
SELECT
  b.*,
  r.name AS room_name
FROM bookings b
JOIN rooms r ON r.id = b.room_id
ORDER BY b.created_at DESC
LIMIT 20;
"@ | ForEach-Object { Convert-BookingRow $_ }

  return @{
    status = 200
    body = @{
      rooms = @($rooms)
      bookings = @($bookings)
      admin = @{
        id = [int]$admin.id
        fullName = $admin.full_name
        email = $admin.email
      }
    }
  }
}

function Handle-SaveRoom {
  param($Request)

  $admin = Require-Admin $Request
  if ($admin.error) { return $admin }

  $body = Parse-JsonBody $Request.BodyBytes
  $roomId = if ($body.id) { [int]$body.id } else { 0 }
  $name = [string]$body.name
  $description = [string]$body.description
  $capacity = [int]$body.capacity
  $price = [int]$body.price
  $inventory = [int]$body.inventory
  $accent = if ($body.accent) { [string]$body.accent } else { "sea" }
  $amenities = @($body.amenities | ForEach-Object { [string]$_ } | Where-Object { $_.Trim() -ne "" })
  $slug = ([string]$body.slug).Trim().ToLowerInvariant()

  if ($name.Trim().Length -lt 3) { return (New-ApiError 400 "Enter a room name.") }
  if ($description.Trim().Length -lt 10) { return (New-ApiError 400 "Enter a longer room description.") }
  if ($capacity -lt 1 -or $price -lt 1 -or $inventory -lt 1) { return (New-ApiError 400 "Capacity, price, and inventory must be positive.") }
  if ($amenities.Count -eq 0) { return (New-ApiError 400 "Add at least one amenity.") }
  if ([string]::IsNullOrWhiteSpace($slug)) {
    $slug = ($name.ToLowerInvariant() -replace "[^a-z0-9]+", "-").Trim("-")
  }

  $amenityValue = [string]::Join("|", $amenities)

  if ($roomId -gt 0) {
    $sql = @"
UPDATE rooms
SET slug = $(Escape-SqlString $slug),
    name = $(Escape-SqlString $name.Trim()),
    description = $(Escape-SqlString $description.Trim()),
    capacity = $capacity,
    price = $price,
    inventory = $inventory,
    amenities = $(Escape-SqlString $amenityValue),
    accent = $(Escape-SqlString $accent)
WHERE id = $roomId;
"@
  } else {
    $sql = @"
INSERT INTO rooms (slug, name, description, capacity, price, inventory, amenities, accent)
VALUES (
  $(Escape-SqlString $slug),
  $(Escape-SqlString $name.Trim()),
  $(Escape-SqlString $description.Trim()),
  $capacity,
  $price,
  $inventory,
  $(Escape-SqlString $amenityValue),
  $(Escape-SqlString $accent)
);
"@
  }

  Invoke-SqliteNonQuery $sql

  return @{
    status = 200
    body = @{ ok = $true }
  }
}

function Handle-Api {
  param($Request)

  $method = $Request.Method.ToUpperInvariant()
  $path = $Request.Path

  if ($method -eq "GET" -and $path -eq "/api/session") { return Handle-Session $Request }
  if ($method -eq "POST" -and $path -eq "/api/register") { return Handle-Register $Request }
  if ($method -eq "POST" -and $path -eq "/api/login") { return Handle-Login $Request }
  if ($method -eq "POST" -and $path -eq "/api/logout") { return Handle-Logout $Request }
  if ($method -eq "GET" -and $path -eq "/api/rooms") { return Handle-Rooms $Request }
  if ($method -eq "POST" -and $path -eq "/api/bookings") { return Handle-CreateBooking $Request }
  if ($method -eq "GET" -and $path -eq "/api/bookings/me") { return Handle-MyBookings $Request }
  if ($method -eq "GET" -and $path -eq "/api/admin/overview") { return Handle-AdminOverview $Request }
  if ($method -eq "POST" -and $path -eq "/api/admin/rooms") { return Handle-SaveRoom $Request }

  if ($method -eq "GET" -and $path -match "^/api/rooms/(\d+)$") {
    return Handle-BookingContext -Request $Request -RoomId ([int]$Matches[1])
  }

  if ($method -eq "GET" -and $path -match "^/api/bookings/([^/]+)$") {
    return Handle-GetBooking -Request $Request -BookingId $Matches[1]
  }

  if ($method -eq "POST" -and $path -match "^/api/bookings/([^/]+)/cancel$") {
    return Handle-CancelBooking -Request $Request -BookingId $Matches[1]
  }

  return (New-ApiError 404 "Endpoint not found.")
}

Initialize-Database

$listener = New-Object System.Net.Sockets.TcpListener([Net.IPAddress]::Parse("127.0.0.1"), $Port)
$listener.Start()

Write-Host ""
Write-Host "Legend Harbor app is running at http://127.0.0.1:$Port"
Write-Host "Customer login/register is available in the app."
Write-Host "Seed admin account: manager@legendharbor.demo / harbor2026"
Write-Host ""

try {
  while ($true) {
    $client = $listener.AcceptTcpClient()

    try {
      $request = Read-Request $client
      if ($null -eq $request) {
        $client.Close()
        continue
      }

      if ($request.Path.StartsWith("/api/")) {
        $result = Handle-Api $request

        if ($result.error) {
          Send-Json -Stream $request.Stream -StatusCode $result.status -Payload @{ error = $result.error }
        } else {
          $headers = if ($result.headers) { $result.headers } else { @() }
          Send-Json -Stream $request.Stream -StatusCode $result.status -Payload $result.body -Headers $headers
        }
      } else {
        Serve-StaticFile -Stream $request.Stream -Path $request.Path
      }
    } catch {
      try {
        Send-Json -Stream $client.GetStream() -StatusCode 500 -Payload @{ error = $_.Exception.Message }
      } catch {
      }
    } finally {
      $client.Close()
    }
  }
} finally {
  $listener.Stop()
}
