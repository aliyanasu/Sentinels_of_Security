# Roblox scripts: the core game loop

These scripts run the vault mission from start to finish: the participant code, the mission briefing, building a password around a passphrase in 60 seconds, the three attack waves playing **one at a time** against a vault in the world, the Secured, Damaged or Breached outcome, and the debrief. They send the password to the Security API once, and save each play session for the UAT. They also include the **live strength meter**, which works on the player's device without calling the API.

Everything is built in code when you press Play, including a simple greybox vault, so there is nothing to place by hand.

> **Already set up the API connection last time?** You only need to add the two new scripts and paste over the changed ones. Jump to [Updating from the test screen](#updating-from-the-test-screen).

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
| `src/shared/Mission.luau` | ModuleScript named **Mission** | ReplicatedStorage > Folder **SoSShared** |
| `src/server/Config.luau` | ModuleScript named **Config** | ServerScriptService > Folder **SoSServer** |
| `src/server/SecurityApi.luau` | ModuleScript named **SecurityApi** | ServerScriptService > Folder **SoSServer** |
| `src/server/Passphrases.luau` | ModuleScript named **Passphrases** | ServerScriptService > Folder **SoSServer** |
| `src/server/VaultWorld.luau` | ModuleScript named **VaultWorld** | ServerScriptService > Folder **SoSServer** |
| `src/server/VaultService.server.luau` | **Script** named **VaultService** | ServerScriptService > Folder **SoSServer** |
| `src/server/ConnectionTest.server.luau` | **Script** named **ConnectionTest** | ServerScriptService > Folder **SoSServer** |
| `src/client/VaultUI.client.luau` | **LocalScript** named **VaultUI** | StarterPlayer > StarterPlayerScripts > Folder **SoSClient** |
| `default.project.json` | Rojo project file (only if you use Rojo) | not copied |
| `tests/strength.spec.luau`, `tests/mission.spec.luau` | Tests for Strength and Mission, run outside Roblox | not copied |

The file ending tells you the script type: `.server.luau` is a Script, `.client.luau` is a LocalScript, and plain `.luau` is a ModuleScript. In Studio, the name is the part before the first dot.

What each one does:

- **Strength**: the entropy maths (equations 1 and 2), the strength label, the password rules and the "fail all waves" result. Both the server and the meter use it.
- **Mission**: the words the game shows about the attacks: what each wave does, why a wave got in, how many capsules are left after each wave, the outcome titles and the debrief tips.
- **Config**: the tunnel address, the wave timings and where the vault stands. **This is the only file you edit.**
- **SecurityApi**: sends requests to the API (`/health`, `/analyze`, `/uat/score`) with the API key, and retries once if the network fails.
- **Passphrases**: the same 1,024 words as `api/data/passphrases.txt`. It is generated, so don't edit it by hand (run `npm run build:roblox` in `api/` after changing the .txt file).
- **VaultWorld**: builds the greybox Data Vault in the Workspace (shield segments, 10 capsules, an attacker drone) and makes it react to each wave.
- **VaultService**: the server side of the mission. It picks the passphrase, runs the 60-second timer, sends the password to `/analyze` **once**, then plays the waves one at a time, keeps the attempts, and saves the session.
- **ConnectionTest**: when you press Play, it calls `/health` and prints in the Output window whether the API is reachable.
- **VaultUI**: every mission screen: welcome (participant code), briefing, vault (timer, password box, live meter), the wave banner and vault status bar, the outcome, the debrief and the end screen. Restyle it later with your designs; keep the remote calls.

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
    Mission             (ModuleScript)
    Strength            (ModuleScript)
ServerScriptService
  SoSServer
    Config              (ModuleScript)
    ConnectionTest      (Script)
    Passphrases         (ModuleScript)
    SecurityApi         (ModuleScript)
    VaultService        (Script)
    VaultWorld          (ModuleScript)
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

4. Now play the mission. See [Playing the mission](#playing-the-mission) below for what each screen does and what to check.
5. Optional: open `api/var/sos.db` with **DB Browser for SQLite** (<https://sqlitebrowser.org>) to see the new rows in `session`, `attempt` and `wave_result`. There is no plaintext password anywhere in it.

## Playing the mission

When you press Play, a grey Data Vault appears about 40 studs in front of the spawn point, with three blue shield bars above the door and ten glowing capsules on a shelf. Then the screens run in this order:

1. **Welcome.** Type a participant code such as `TEST01` and click **Continue**. This screen is for your study, not the story: the code is how each player's results are stored without their name, and it shows the "never type your real password" warning before anyone types anything. Give each UAT participant their code on paper.
2. **Mission briefing.** The Sentinel's mission, the three attacks that are coming, and what each one costs (a shield segment and 3 capsules). Click **Lock the vault**: the 60-second timer starts now.
3. **Vault.** The screen shows the passphrase, for example `"acorn"`, the timer bar and the live meter. Type a password that contains it, such as `Acorn!23`. The **meter moves as you type**, with no network involved. Click **Confirm** or press Enter. If time runs out, whatever is in the box is used.
4. **The waves.** The camera swings round to the vault and each wave plays on its own, about 9 seconds each:
   - a banner at the top names the attack, says what it does and how fast it guesses, and shows example guesses scrolling past;
   - the red drone fires at the vault's shield;
   - the banner then says **BLOCKED** (with how long cracking would take) or **CRACKED** (with how long it took and why);
   - a cracked wave breaks a shield bar on the vault and on the status bar at the bottom, and 3 capsules float away.
5. **Outcome.** **VAULT SECURED** (all three blocked, 10 capsules kept, the shield glows green), **VAULT DAMAGED** (7 or 4 kept) or **VAULT BREACHED** (all 10 lost, the door blows open).
6. **Debrief.** The passphrase, the strength label from the API, what each wave did, how the first successful attack works in real life, and tips for a stronger password. Click **Try again with a new passphrase** for another attempt, or **Finish mission** to save.
7. **Mission complete.** The API terminal shows `POST /uat/score 201`, and the Output window shows `[SoS] Session saved for TEST01`.

Passwords to try (replace `acorn` with your passphrase):

| Password | What should happen |
|---|---|
| `acorn` | Breached: every wave gets in |
| `acornpassword` | Breached: Wave 1 finds "password" in the top 1,000 list |
| `Acorn!23` | Damaged, 4 capsules kept: Wave 1 blocked, Waves 2 and 3 crack it |
| `Acorn_P@ssw0rd!` | Damaged, 7 kept: Wave 2 undoes the @ and 0 tricks and finds "password" |
| `Acorn!2024` | Damaged, 7 kept: Waves 1 and 2 blocked, brute force cracks it |
| `acornK7#mQ2!xLp9&` | Secured, all 10 kept |

Also worth testing: let the timer reach zero with an empty box (the vault is breached without calling the API, and the debrief explains why), and stop the tunnel then click Confirm (you see "Can't reach the vault server" and a Retry button).

### Changing the timings or moving the vault

In **Config**:

- `WAVE_ATTACK_SECONDS`, `WAVE_RESULT_SECONDS`, `WAVE_INTRO_SECONDS` and `OUTCOME_SECONDS` set how long each part of the wave playback lasts.
- `VAULT_POSITION` sets where the vault stands. Or, easier: add an anchored **Part** to the Workspace, name it `VaultSpot`, and move and turn it where you want the vault. The vault's door faces the part's front (the side shown by the **Front** surface). The part turns invisible when the game starts.

The capsule hunt (Loop 1) is not built yet, so `REQUIRE_ALL_CAPSULES` stays `false` and the vault starts full. When the capsule script exists, it sets the player's `CapsulesCollected` attribute, and you set this to `true`.

## Updating from the test screen

If you already followed this guide for the API connection test, do only this (Option A, copy and paste):

1. Add two **new** ModuleScripts, exactly as in the table at the top:
   - **Mission** in ReplicatedStorage > SoSShared, from `src/shared/Mission.luau`;
   - **VaultWorld** in ServerScriptService > SoSServer, from `src/server/VaultWorld.luau`.
2. Paste the new version over these three existing scripts: **Config**, **VaultService** and **VaultUI**.
3. In **Config**, put your current tunnel address back in `API_BASE_URL` (pasting the new file replaced it).
4. Press Play.

With Rojo (Option B), just pull the new files: `rojo serve` picks them up by itself.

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
                    │  then plays Wave 1, 2, 3 one at a time ──► VaultEvent to VaultUI (banner, status bar)
                    │                                         ──► VaultWorld (the vault in the Workspace reacts)
                    ▼
                  SecurityApi  ── HTTPS + x-api-key secret ──►  Cloudflare tunnel  ──►  Express API on the laptop
                    ▲                                                                   │ POST /analyze
                    └──── entropy, label, 3 waves, vault outcome, password_hmac ◄───────┘
                    │
                  Finish, or player leaves: POST /uat/score with HMACs only, never passwords
```

Rules this follows from the plan:

- **Never trust the client.** The timer, passphrase, attempts and results live on the server. The LocalScript only draws, and every value it sends is checked.
- **One HTTP call per password.** The meter is local; only Confirm or timer zero reaches the API. The API returns all three waves at once, but the server holds the result back and plays the waves one at a time, so the player experiences them in sequence. The client only receives the full result for the debrief, after the last wave.
- **Timer zero** submits whatever the player typed. Empty input, or input without the passphrase, fails all three waves without calling the API, and is saved with `password_hmac` missing (stored as null).
- **HTTP failure:** one automatic retry, then "Can't reach the vault server" with a Retry button. No made-up results. The timer stops once a password is sent, so a slow network never costs the player time.
- **Retry** gives a new passphrase as a new attempt in the same session. **Finish** (or leaving the game) saves the session.
- **No plaintext anywhere.** The password exists only in server memory and the HTTPS request. Output never prints it; the client never receives the HMAC.
- **The meter is an estimate.** It cannot see the attack word lists, so a password like `froggypassword` can look Fair on the meter and still be cracked by the rule-based wave. The label the player keeps comes from the API.

## Checking the Luau code (optional)

`tests/strength.spec.luau` checks Strength against the test vectors in the API README, and `tests/mission.spec.luau` checks the capsule and shield counts per wave and the debrief tips. With the Luau command-line tool (<https://github.com/luau-lang/luau/releases>) installed:

```
luau roblox/tests/strength.spec.luau
luau roblox/tests/mission.spec.luau
```

They print `All Strength checks passed.` and `All Mission checks passed.`
