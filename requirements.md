# Top Trumps Dynamic Engine - Developer Requirements

> **Status (2026-07-05):** implemented as "Top-It". The design decisions
> agreed after this doc was written are recorded in section 0 below and
> override the original text where they differ (notably: the "limbo"
> rule in 2.D was replaced by "tied round scores nothing"). Protocol and
> server details: `server/README.md`.

## 0. Locked Design Decisions (2026-07-05)

- **Match shape:** 2–4 players, 7 cards each dealt from ONE shared
  shuffled 50-card deck (no duplicate cards between players). Hands are
  FREE CHOICE (card-choice variant, added 2026-07-05): each round the
  picker leads any card face up + names the stat; everyone else sees the
  full lead card and answers simultaneously (blind to each other) with
  any card from their own hand — so a sure loss can be paid with your
  weakest card. Game ends after 7 rounds, most rounds won wins. 10s timer
  per phase (pick and respond).
- **Picking:** random player leads round 1; after that the last round's
  winner. Tied round → nobody scores, all played cards discarded, same
  picker leads again.
- **Golden point:** tied for the lead after round 7 → all tied players
  face off: 3 face-down cards each from a fresh shuffle of the FULL deck,
  blind-pick one, random stat decides; repeats until the tie breaks.
- **Modes:** VS COMPUTER (offline bot, casual), ARENA (random 1v1 queue,
  guests allowed), HOST/JOIN (5-char room code, sign-in required, host can
  fill seats with AI up to 4 total).
- **Leaderboard:** PVP only — ranked iff every seat is human. Split into
  three brackets: 1v1, 3-player, 4-player. Wins attributed to signed-in
  accounts (Google sign-in, same auth flow as i-know-flags).
- **Deck schema v2:** stat definitions (key, label, higher_wins) live once
  at deck level; cards carry only values (`decks/modern-classics.json`).
- **Stack:** Godot 4.4 client (this folder), Node.js server (`server/`),
  SQLite for dev / MySQL 5.5-compatible for prod, WebSocket transport,
  `config.js` + gitignored `config.dev/qa/prod.js` server-side and
  gitignored `client_config.cfg` client-side. Desktop-first, mobile-friendly
  layout; HTML5 export done manually.

## 1. Project Overview
This project is a modular, data-driven digital card game engine built in Godot 4.x. The architecture must separate game logic from deck data, allowing any theme to be plugged in via configuration files. 

**Database Architecture:**
The backend layer must seamlessly transition between environments. Implement local data storage and API mocking using **SQLite** for development. Production will rely on **MySQL**. Ensure all schema definitions and SQL queries are standard enough to run on both via your chosen ORM or database driver (whether you structure the backend in Node.js, PHP, Python, or directly through Lua scripting on a dedicated game server).

## 2. Core UI & Screens

### A. Landing Page
*   Title/Logo placeholder.
*   Main navigation buttons: **Play**, **Leaderboard**, **Settings**, **About**.

### B. Settings Menu
*   **Audio Options:** Sliders for Global Volume, Music Volume, and SFX Volume. (Bind these to Godot AudioServer buses).
*   **Player Setup:** A text input field for the user to set/update their `Player Name`. Save this locally via `ConfigFile` or Godot's `FileAccess` so it persists between sessions before formal account syncing is built.

### C. About Section
*   Static text page explaining the rules of the game and version details. Include a "Back" button to return to the Landing Page.

### D. Play Setup & Game Loop
*   **Mode Selection:** 
    *   `1v1 Local/Bot`: Player vs. a simplified state-machine AI. The AI simply picks its highest statistical value when it has the turn.
    *   `1v1 Online`: Matchmaking against another human player.
*   **The UI Layout:** 
    *   Active card displayed in the center/left.
    *   Opponent's card back displayed opposite.
    *   Dynamic list of stats generated from the JSON deck schema.
    *   Card image placeholder (Use a temporary Godot vector shape or SVG).
*   **Resolution:** If a stat is chosen, the engine must compare both values, taking into account the `higher_wins` boolean. If tied, cards move to a temporary "limbo" array to be won on the subsequent turn.

### E. Leaderboard
*   Fetch a paginated list of top players (Rank, Player Name, Score/Wins) from the database API. 

## 3. Database Schema (SQLite / MySQL)

Ensure the backend initializes these core tables:

```sql
CREATE TABLE users (
    id INTEGER PRIMARY KEY AUTOINCREMENT, -- Use AUTO_INCREMENT in MySQL
    player_name VARCHAR(50) NOT NULL,
    total_wins INTEGER DEFAULT 0
);

CREATE TABLE leaderboards (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    user_id INTEGER,
    score INTEGER DEFAULT 0,
    FOREIGN KEY(user_id) REFERENCES users(id)
);
```
*(Note: Deck and Card data should not live in the relational database unless we want users to build custom decks later. For now, decks should be bundled as JSON payloads within the Godot client).*

## 4. Demo Deck Payload (1990-2010 Cars)

The engine must dynamically parse the following JSON structure to render the cards. The UI must adapt to show exactly the stats provided in this payload without hardcoding the words "Horsepower" or "Top Speed" into the UI nodes.

```json
{
  "deck_name": "Modern Classics 1990-2010",
  "cards": [
    {
      "id": "car_001",
      "name": "1990 Honda NSX",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 181,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.5,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 329,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_002",
      "name": "1990 Lamborghini Diablo",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 173,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.4,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 392,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_003",
      "name": "1991 Bugatti EB110",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 179,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.8,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 297,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 1998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_004",
      "name": "1991 Mazda RX-7",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 169,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.6,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 310,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_005",
      "name": "1992 McLaren F1",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 162,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 5.5,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 231,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_006",
      "name": "1992 Jaguar XJ220",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 170,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 5.3,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 286,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_007",
      "name": "1993 Toyota Supra",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 187,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.2,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 380,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_008",
      "name": "1994 Aston Martin DB7",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 188,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.2,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 398,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 7993,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_009",
      "name": "1994 Ferrari F355",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 185,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.4,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 444,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5204,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_010",
      "name": "1995 Porsche 911 Turbo (993)",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 185,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.8,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 433,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_011",
      "name": "1995 Nissan Skyline GT-R R33",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 186,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.8,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 472,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_012",
      "name": "1996 Dodge Viper GTS",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 183,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.1,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 395,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 6162,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_013",
      "name": "1996 Lotus Elise",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 170,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 5.2,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 294,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2498,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_014",
      "name": "1997 Chevrolet Corvette C5",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 176,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.1,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 404,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_015",
      "name": "1998 Subaru Impreza 22B",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 188,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.5,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 483,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_016",
      "name": "1998 Nissan Skyline GT-R R34",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 168,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 5.1,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 352,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_017",
      "name": "1999 Pagani Zonda C12",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 183,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.8,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 507,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2498,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_018",
      "name": "1999 Ferrari 360 Modena",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 172,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.2,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 365,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_019",
      "name": "2000 BMW M3 (E46)",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 195,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.1,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 498,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_020",
      "name": "2001 Porsche 911 GT2 (996)",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 184,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.4,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 376,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_021",
      "name": "2001 Lamborghini Murcielago",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 194,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.7,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 500,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5204,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_022",
      "name": "2002 Ferrari Enzo",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 190,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.6,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 485,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_023",
      "name": "2002 Koenigsegg CC8S",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 198,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.6,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 498,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_024",
      "name": "2003 Ford GT",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 199,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.6,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 568,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_025",
      "name": "2003 Bentley Continental GT",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 181,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.3,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 505,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_026",
      "name": "2004 Porsche Carrera GT",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 193,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.6,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 520,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 1998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_027",
      "name": "2004 Maserati MC12",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 195,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.0,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 469,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_028",
      "name": "2005 Aston Martin V8 Vantage",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 197,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.6,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 571,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_029",
      "name": "2005 Bugatti Veyron 16.4",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 191,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.1,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 463,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2498,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_030",
      "name": "2006 Audi R8",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 193,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.3,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 552,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5204,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_031",
      "name": "2006 Ferrari 599 GTB",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 186,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.6,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 516,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 1998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_032",
      "name": "2007 Nissan GT-R (R35)",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 198,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.7,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 563,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_033",
      "name": "2007 Alfa Romeo 8C Competizione",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 187,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.8,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 523,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_034",
      "name": "2008 Chevrolet Corvette ZR1",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 209,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.3,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 605,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_035",
      "name": "2008 Lamborghini Gallardo LP560",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 201,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.2,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 669,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_036",
      "name": "2009 Ferrari 458 Italia",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 216,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.0,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 674,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_037",
      "name": "2009 Aston Martin One-77",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 196,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 2.9,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 623,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_038",
      "name": "2010 Lexus LFA",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 209,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 2.9,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 690,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5204,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_039",
      "name": "2010 McLaren MP4-12C",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 189,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.8,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 512,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 6162,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_040",
      "name": "2010 Mercedes-Benz SLS AMG",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 210,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 2.7,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 678,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_041",
      "name": "1999 Mitsubishi Lancer Evo VI",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 175,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.2,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 381,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 1998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_042",
      "name": "1999 Honda S2000",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 182,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.9,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 498,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_043",
      "name": "2006 Dodge Charger SRT8",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 206,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.4,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 615,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 4998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_044",
      "name": "2007 Ford Mustang Shelby GT500",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 199,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.5,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 596,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 6162,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_045",
      "name": "2004 Pontiac GTO",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 199,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.7,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 549,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 2498,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_046",
      "name": "2006 Audi RS4",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 207,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.1,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 623,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_047",
      "name": "2005 BMW M5 (E60)",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 181,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.1,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 512,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 5998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_048",
      "name": "2004 Subaru WRX STI",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 191,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.5,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 421,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3799,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_049",
      "name": "2006 Lotus Exige S",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 193,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 4.4,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 521,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3998,
          "higher_wins": true
        }
      }
    },
    {
      "id": "car_050",
      "name": "2004 Volkswagen Golf R32",
      "image": "placeholder.svg",
      "stats": {
        "Top Speed (mph)": {
          "value": 185,
          "higher_wins": true
        },
        "0-60 mph (sec)": {
          "value": 3.8,
          "higher_wins": false
        },
        "Horsepower (bhp)": {
          "value": 526,
          "higher_wins": true
        },
        "Engine Size (cc)": {
          "value": 3998,
          "higher_wins": true
        }
      }
    }
  ]
}
```
