# Roblox scripts: connecting the game to the Security API

These scripts let the Roblox game send a password to the Security API, show the three attack waves, and save each play session for the UAT. They also include the **live strength meter**, which works on the player's device without calling the API.

You will do this once, in about 20 minutes:

1. Start the Security API on your laptop.
2. Start a Cloudflare tunnel, so Roblox can reach your laptop over the internet.
3. Put the scripts into Roblox Studio.
4. Tell the scripts the tunnel address.
5. Turn on HTTP requests and add the API key as a secret.
6. Press Play and check that it works.

After that, each time you come back you only repeat steps 1, 2 and 4 (see [Every time you come back](#every-time-you-come-back)).

---

## What is in this folder

| File | What it is in Studio | Where it goes in Studio |
|---|---|---|
| `src/shared/Strength.luau` | ModuleScript named **Strength** | ReplicatedStorage > Folder **SoSShared** |
| `src/server/Config.luau` | ModuleScript named **Config** | ServerScriptService > Folder **SoSServer** |
| `src/server/SecurityApi.luau` | ModuleScript named **SecurityApi** | ServerScriptService > Folder **SoSServer** |
| `src/server/Passphrases.luau` | ModuleScript named **Passphrases** | ServerScriptService > Folder **SoSServer** |
| `src/server/VaultService.server.luau` | **Script** named **VaultService** | ServerScriptService > Folder **SoSServer** |
| `src/server/ConnectionTest.server.luau` | **Script** named **ConnectionTest** | ServerScriptService > Folder **SoSServer** |
| `src/client/VaultUI.client.luau` | **LocalScript** named **VaultUI** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `default.project.json` | Rojo project file (only if you use Rojo) | not copied |
| `tests/strength.spec.luau` | Tests for Strength, run outside Roblox | not copied |

The file ending tells you the script type: `.server.luau` is a Script, `.client.luau` is a LocalScript, and plain `.luau` is a ModuleScript. In Studio, the name is the part before the first dot.

What each one does:

- **Strength**: the entropy maths (equations 1 and 2), the strength label, the password rules and the "fail all waves" result. Both the server and the meter use it.
- **Config**: the tunnel address and a few settings. **This is the only file you edit.**
- **SecurityApi**: sends requests to the API (`/health`, `/analyze`, `/uat/score`) with the API key, and retries once if the network fails.
- **Passphrases**: the same 1,024 words as `api/data/passphrases.txt`. It is generated, so don't edit it by hand (run `npm run build:roblox` in `api/` after changing the .txt file).
- **VaultService**: the server side of the vault. It picks the passphrase, runs the 60-second timer, sends the password to `/analyze` **once**, keeps the attempts, and saves the session.
- **ConnectionTest**: when you press Play, it calls `/health` and prints in the Output window whether the API is reachable.
- **VaultUI**: a plain test screen with the briefing, the password box, the live strength meter, and the wave results. Swap it for your designed UI later.

---

## Step 1: Start the Security API

You need **Node.js 20 or newer**. Check by opening a terminal (Windows: press Start, type `cmd`, press Enter) and typing:

```
node --version
```

If it says "not recognized" or a number below 20, install the LTS version from <https://nodejs.org> and open a new terminal.

Then, in the terminal, go to the `api` folder of this project. For example, if the project is in your Documents folder:

```
cd Documents\Sentinels_of_Security\api
```

The first time only:

```
npm install
copy .env.example .env
```

(On a Mac, use `cp .env.example .env` instead of `copy`.)

Open `api\.env` in Notepad (or any text editor). You need two long random strings, one for `API_KEY` and one for `HMAC_SECRET`. Run this command twice and copy each result into the file:

```
node -e "console.log(require('crypto').randomBytes(32).toString('hex'))"
```

The file should look like this, with your own values:

```
API_KEY=3b1f...64 characters...
HMAC_SECRET=9c2e...64 different characters...
PORT=3000
```

> **Never share `.env` or commit it to GitHub.** It is already listed in `.gitignore`, so Git ignores it.

Now start the API:

```
npm start
```

You should see `Security API listening on http://localhost:3000`. **Leave this window open.** The API stops when you close it.

## Step 2: Start the Cloudflare tunnel

Roblox servers cannot reach `localhost` on your laptop. A Cloudflare "quick tunnel" gives your laptop a temporary public `https://` address for free, with no account.

Install `cloudflared` once. Open a **second** terminal window and run:

- **Windows:** `winget install --id Cloudflare.cloudflared` (then close and reopen the terminal)
- **Mac:** `brew install cloudflared`

If `winget` does not work, download the Windows installer from Cloudflare's downloads page: <https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/downloads/>.

Start the tunnel:

```
cloudflared tunnel --url http://localhost:3000
```

After a few seconds it prints a box with an address like:

```
https://quiet-river-sample-words.trycloudflare.com
```

Copy that address. **Leave this window open too.** Closing it closes the tunnel.

Quick check: paste the address followed by `/health` into your web browser, for example `https://quiet-river-sample-words.trycloudflare.com/health`. You should see:

```
{"error":"UNAUTHORIZED","message":"Missing or wrong x-api-key header."}
```

That error is good news: it means the internet can reach your API, and the API is correctly refusing requests without the key.

> A quick tunnel gets a **new address every time** you start it. That is why the address goes in one place (Config), so it is easy to update.

## Step 3: Put the scripts into Roblox Studio

Pick **one** of these two ways.

### Option A: copy and paste (easiest, no extra tools)

1. Open your place in Roblox Studio. Open the **Explorer** window (View tab > Explorer) and the **Output** window (View tab > Output).
2. Make the three folders:
   - Hover over **ReplicatedStorage**, click the **+**, choose **Folder**, and rename it `SoSShared`.
   - Do the same under **ServerScriptService**, and name it `SoSServer`.
   - Under **StarterPlayer**, open **StarterPlayerScripts**, add a Folder, and name it `SoSClient`.
3. For each row of the table in [What is in this folder](#what-is-in-this-folder):
   - Hover over the folder, click **+**, and pick the type it says (**ModuleScript**, **Script** or **LocalScript**).
   - Rename it to the name in the table (for example `Strength`). The names must match exactly, including capitals.
   - Open the file on GitHub (or on your computer), select all the text, copy it, and paste it over everything in the Studio script.

You should end up with this in the Explorer:

```
ReplicatedStorage
  SoSShared
    Strength            (ModuleScript)
ServerScriptService
  SoSServer
    Config              (ModuleScript)
    ConnectionTest      (Script)
    Passphrases         (ModuleScript)
    SecurityApi         (ModuleScript)
    VaultService        (Script)
StarterPlayer
  StarterPlayerScripts
    SoSClient
      VaultUI           (LocalScript)
```

When a file changes on GitHub later, paste the new version over the old one.

### Option B: Rojo (keeps Studio in sync with the files automatically)

Rojo copies the files into Studio for you every time you save, so Git and Studio never drift apart.

1. Install Rojo 7 by following <https://rojo.space/docs/v7/getting-started/installation/>. Install both the command-line tool and the Studio plugin.
2. In a terminal, go to the `roblox` folder of this project and run `rojo serve`.
3. In Studio, open the **Plugins** tab, click **Rojo**, then **Connect**.

The folders and scripts appear in the right places by themselves. Edit the `.luau` files in a code editor (VS Code works well), not in Studio, or Rojo will overwrite your changes.

## Step 4: Paste the tunnel address into Config

Open **ServerScriptService > SoSServer > Config** and replace the address on this line with the one from step 2:

```lua
API_BASE_URL = "https://quiet-river-sample-words.trycloudflare.com",
```

Keep the quotes and the comma. Keep the `https://`. Don't put a `/` at the end.

> Do **not** paste the API key into Config or any other script. Scripts end up in Git. The key goes in a Roblox secret (next step).

## Step 5: Turn on HTTP requests and add the API key

### 5a. Publish the place and allow HTTP requests

Experience Settings only work for a published place.

1. If you have not published yet: **File > Publish to Roblox**, and give it a name.
2. Open **File > Experience Settings** (on older Studio versions this is **Home > Game Settings**).
3. Click **Security** and switch on **Allow HTTP Requests**. Click **Save**.
4. While you are in Experience Settings, the plan recommends setting **Places > Max Players** (or **Basic Info**, depending on your version) to **1**, so each server holds one player's mission.

### 5b. Add the API key as a secret

Roblox keeps API keys in a **Secrets Store**, so the key never appears in a script. The game reads it with `HttpService:GetSecret("SOS_API_KEY")`. Secrets can only be used on the server, and only for the domain you allow (here `*.trycloudflare.com`, which covers every quick tunnel address).

In the terminal inside the `api` folder (stop the API with Ctrl+C first, or use a third terminal), run:

```
npm run roblox:secret
```

It prints your key in the two forms Roblox needs. Then:

**For testing in Studio (pressing Play):**

1. **File > Experience Settings > Security > Local Secrets.**
2. Add a secret with the **Name** `SOS_API_KEY`, the **base64** value the command printed, and the **Domain** `*.trycloudflare.com`.
3. If Studio shows a single text box instead of a form, paste the one-line JSON the command printed, for example: `{"SOS_API_KEY": ["bXlLZXk...", "*.trycloudflare.com"]}`.
4. Save.

Studio needs the base64 form of the key. If it is not base64, Roblox stops the request with a "Header has unallowed character" error.

**For the live game and Team Test:**

1. Open the Creator Hub (<https://create.roblox.com/dashboard/creations>) and click your experience.
2. Find **Secrets** in the left menu and click **Create Secret**.
3. Name: `SOS_API_KEY`. Secret: the **plain** key (exactly as in `.env`). Domain: `*.trycloudflare.com`.

Your laptop, the API and the tunnel must be running whenever someone plays. If you close any of them, players will see "Can't reach the vault server".

## Step 6: Test the connection

1. Check the two terminal windows are still running (the API and the tunnel).
2. In Studio, press **Play** (F5).
3. Look at the **Output** window. Within a few seconds you should see:

   ```
   [SoS] Checking the Security API at https://....trycloudflare.com ...
   [SoS] Connected to the Security API v0.1.0 (top1000=1000, rules=50000, passphrases=1024)
   ```

   and in the API terminal a line like `GET /health 200 1.2ms`.

   If you see `Could not connect` instead, the line after it says why. See [Troubleshooting](#troubleshooting).

4. Now try the whole flow in the game window:
   - Type a participant code such as `TEST01` and click **Start**.
   - The screen shows your passphrase, for example `"acorn"`. Type a password that contains it, such as `Acorn!23`. The **meter moves as you type**, with no network involved.
   - Click **Confirm**. The API terminal shows one `POST /analyze 200` line with an `hmac=` prefix (the password itself is never printed).
   - The game shows the three waves and the vault result. Try a strong one too, such as `acornK7#mQ2!xLp9&`.
   - Click **Finish**. The API terminal shows `POST /uat/score 201`, and the Output window shows `[SoS] Session saved for TEST01`.
5. Optional: open `api/var/sos.db` with **DB Browser for SQLite** (<https://sqlitebrowser.org>) to see the new rows in `session`, `attempt` and `wave_result`. There is no plaintext password anywhere in it.

Also worth testing: let the timer reach zero with an empty box (the vault is breached without calling the API), and stop the tunnel then click Confirm (you see "Can't reach the vault server" and a Retry button).

## Every time you come back

1. Terminal 1, in `api`: `npm start`
2. Terminal 2: `cloudflared tunnel --url http://localhost:3000`
3. Copy the new `https://....trycloudflare.com` address into **Config** in Studio (and publish again if you test the live game).

The secrets and the HTTP setting stay saved; you don't need to redo step 5.

## Troubleshooting

| What you see in Output | What it means | What to do |
|---|---|---|
| `Set API_BASE_URL in ... Config` | Config still has the example address | Step 4 |
| `HTTP requests are off` | Allow HTTP Requests is off | Step 5a, then press Play again |
| `Could not read the secret "SOS_API_KEY"` | No secret with that name for this place | Step 5b. Check the name is exactly `SOS_API_KEY` and the domain is `*.trycloudflare.com` |
| `not usable in a header` or `unallowed character` | The Studio local secret is not base64 | Use the base64 value from `npm run roblox:secret` |
| `The API rejected the key` (401) | The secret does not match `API_KEY` in `.env` | Run `npm run roblox:secret` again and re-enter it. If you changed `.env`, restart `npm start` |
| `HttpError: ...` / `ConnectFail` / `HTTP 502` / `HTTP 530` | Roblox can't reach your laptop | Check both terminal windows are running, and that Config has the **current** tunnel address. Try `/health` in a browser (step 2) |
| `Number of requests exceeded limit` | More than 500 requests a minute | Should not happen, since there is one request per password. Check nothing is calling the API in a loop |

## How it works (for Chapter 4)

```
Player types  ──►  VaultUI (LocalScript)
                    │  live meter: Strength.estimate() on the device, no network
                    │  draft text to the server a few times a second (RemoteEvent)
                    ▼
                  VaultService (Script, server)
                    │  Confirm, or timer zero: ONE call
                    ▼
                  SecurityApi  ── HTTPS + x-api-key secret ──►  Cloudflare tunnel  ──►  Express API on the laptop
                    ▲                                                                   │ POST /analyze
                    └──── entropy, label, 3 waves, vault outcome, password_hmac ◄───────┘
                    │
                  Finish, or player leaves: POST /uat/score with HMACs only, never passwords
```

Rules this follows from the plan:

- **Never trust the client.** The timer, passphrase, attempts and results live on the server. The LocalScript only draws, and every value it sends is checked.
- **One HTTP call per password.** The meter is local; only Confirm or timer zero reaches the API.
- **Timer zero** submits whatever the player typed. Empty input, or input without the passphrase, fails all three waves without calling the API, and is saved with `password_hmac` missing (stored as null).
- **HTTP failure:** one automatic retry, then "Can't reach the vault server" with a Retry button. No made-up results. The timer stops once a password is sent, so a slow network never costs the player time.
- **Retry** gives a new passphrase as a new attempt in the same session. **Finish** (or leaving the game) saves the session.
- **No plaintext anywhere.** The password exists only in server memory and the HTTPS request. Output never prints it; the client never receives the HMAC.
- **The meter is an estimate.** It cannot see the attack word lists, so a password like `froggypassword` can look Fair on the meter and still be cracked by the rule-based wave. The label the player keeps comes from the API.

## Checking the Luau code (optional)

`tests/strength.spec.luau` checks Strength against the test vectors in the API README. With the Luau command-line tool (<https://github.com/luau-lang/luau/releases>) installed:

```
luau roblox/tests/strength.spec.luau
```

It prints `All Strength checks passed.`
