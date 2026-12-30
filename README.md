<p align="center">
  <img src=".github/sorryofficer-title.svg" alt="Sorry Officer!" width="100%">
</p>

<p align="center">
  <b>Police in GTA VI pull you over for speeding, red lights and bad driving.</b><br>
  Pull over and take the ticket, or drive off and be wanted.
</p>

<p align="center">
  <a href="https://github.com/keiranross/sorryofficer/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/keiranross/sorryofficer?style=flat-square&color=2b3240&label=release"></a>
  <img alt="GTA VI 1.0.2.1" src="https://img.shields.io/badge/GTA%20VI-1.0.2.1-E81B2C?style=flat-square">
  <img alt="Built for VISE" src="https://img.shields.io/badge/built%20for-VISE-2160F0?style=flat-square">
  <img alt="One Luau script" src="https://img.shields.io/badge/Luau-one%20script-2b3240?style=flat-square">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-2b3240?style=flat-square">
</p>

---

Police cars driving around the city watch the road. If one sees you speeding
or driving through a red light, it waits until you've driven past it, then puts
its lights and siren on and follows you. Pull over and stop: the police car
parks behind you, the officer walks up to your window and writes you a ticket,
then drives on. Drive off instead and you're wanted. The fine comes out of your
cash.

Now and then the officer lets you off with a warning, and a speed limit sign
next to the map shows the limit of the road you're on.

Police pull over other drivers they see speeding too.

The game has few police cars on the road, so Sorry Officer! adds some: extra
patrols drive around near you, and you can choose how many. It's a single Luau
script for [VISE](https://github.com/letilav0/VISE).

## Install

You need GTA VI **1.0.2.1** on PC and
[VISE](https://github.com/letilav0/VISE) **v0.4.0** or newer. Paying the
ticket needs VISE **v0.5.2** or newer; with an older VISE you get the ticket
but keep your money.

1. Install VISE into your game folder by following its README.
2. Download `sorryofficer.luau` from the
   [latest release](https://github.com/keiranross/sorryofficer/releases/latest)
   and copy it into the `scripts` folder VISE loads Luau scripts from.
3. Start the game, or carry on playing: VISE loads the script at once.

To take it out again, delete `sorryofficer.luau`.

## What gets you pulled over

- **Speeding:** faster than the speed limit of the road you're on (the game's
  own limit for that road) by more than `speed_slack_mph`, for two seconds.
- **Running a red light:** the game marks a car that is waiting at a red light.
  Drive past one going the same way and you've gone through the red. Turning at
  a light never counts, and a red light with no car waiting at it can't be seen.

- **Hitting someone on foot** with your car, going 13 mph or more.
- **Driving on the wrong side of the road** (against the traffic) for 6 seconds
  in a row: left of the centre line of a two-way road. A quick overtake doesn't
  count, and neither does turning or going through a junction, or a one-way road.
- **Driving at night with your headlights switched off**, for 8 seconds.
- **Crashing into another car** at 25 mph or more. A bump at low speed doesn't
  count, and neither does someone driving into you while you wait.

A police car has to be within `police_see_m` to see it, and has to have a
clear view of you: not from behind a building, and not from a bridge or road
above or below you. Going far over the
limit (`wanted_over_mph`) skips the stop: you're wanted straight away. Each
offence can be switched off, and each fine changed, in the settings.

## A traffic stop

1. The police car that saw you waits until it's behind you, then lights you up
   and a **PULL OVER** notice comes up.
2. Stop within 45 seconds. The police car pulls in about 9 m behind your car.
   You can back up toward it; that isn't driving off. If it goes past you, it
   pulls in ahead of you instead and the officer walks back; one that comes up
   the next lane stops level with your car rather than rolling on.
   If the police car gets no nearer for 10 seconds, the officer has lost you:
   a **FREE TO GO** notice comes up, and you can leave without being wanted.
3. The officer gets out, walks to your window and writes a **ticket** listing
   what you did and the fine: $75 to $450 for speeding (by how far over),
   $200 for a red light, $500 for hitting someone, $250 for the wrong side,
   $100 for no headlights, $300 for a crash. The fine is taken from your cash,
   and from your bank when your cash isn't enough (`pay_tickets`). One stop in
   four (`warning_chance`) you get a **warning** instead: no fine.
4. The officer gets back in and drives on. Once you have the ticket you may
   drive on too.

Don't stop, keep driving fast away from the police car, or drive off before you
have the ticket, and you get the wanted level set by `wanted_if_you_drive_off`. If the
game itself makes you wanted during a stop, its own police take over.

Nothing happens while you're already wanted, driving a police car, or on duty
in viDuty.

Once you lose your stars, or the game holds a wanted score against you for a
minute without giving you any, the police stand down instead of following you.

## A stolen car

If the game marks the car you're stopped in as stolen, the stop is
**high-risk**. Stop as usual; the officer gets out with a gun drawn, keeps their
distance and orders you out. Get out within 30 seconds and wait by the car: the
car is taken from you and you're fined $1000 on top of the rest. Drive off,
stay in the car, or get back in it, and you get the wanted level set by
`wanted_if_stolen`. You never get a warning in a stolen car.

## Ticket texts (off by default)

With `ticket_texts = true`, each ticket and warning also arrives on your phone
as a text from **Police**, naming the police of the area, what you did, the fine
and what you paid. It's off by default because the game has no way for a mod to
add a contact that texts you: the texts go into the thread of one of the game's
own side-job contacts (Omar D. from the Vice City airport job, Jason's phone),
and they stay in your save for good. Without Sorry Officer! they show the game's
own words again. The phone keeps your last two.

## The speed limit sign

While you drive on a road with a speed limit, a US speed limit sign sits just
right of the map, its bottom level with the map's bottom. It shows the game's
own limit for the road, rounded to 5 mph (10 km/h with `metric = true`). It
flashes when the limit drops, and the number turns red while you're over the
limit by more than `speed_slack_mph`. It's hidden on foot, on roads without a
limit and during missions. If your map sits somewhere else, move the sign with
`speed_sign_right` and `speed_sign_up`, or resize it with `speed_sign_size`.
Set `speed_sign = false` to turn it off. The sign needs VISE **v0.6.2** or newer.

## Extra patrols

The game has few police cars on the road. Sorry Officer! keeps up to
`extra_patrols` more driving around near you: a police car with one officer,
put on a road out of sight and left to drive around like any other car. Each
one belongs to the police of the area it appears in, with that agency's
officers and the same cars the game itself sends there, down to the livery:
Vice Beach, Capri and Vice City Buffalos, Hamlet and Port Gellhorn Staniers,
Key Lento and Ambrosia Lowlines, sheriffs' Bison pickups and Landstalkers, and
so on. One that falls
far behind is let go and a new one comes in somewhere near you. One that stands
still too long is set driving again, then sent away once you can't see it. No
new patrols are made during your traffic stop, while you're wanted, on a
mission or on duty in viDuty.
Set `extra_patrols = 0` for only the game's own police.

## Other drivers

Police near you pull over other drivers they see speeding, at most one every
`pull_over_others_every_s` seconds (and not every speeder they see). The driver
pulls in to the side of the road, the police car parks behind with its lights
on, and the officer walks up to the driver's window, then both drive on. Set
`pull_over_others_every_s = 0` to turn this off.

## Settings

At the top of `sorryofficer.luau`:

| Setting | Default | What it does |
| :--- | :--- | :--- |
| `speeding` | `true` | police pull you over for speeding |
| `red_lights` | `true` | police pull you over for running a red light |
| `speed_slack_mph` | `8` | how far over the limit you may go, in mph |
| `metric` | `false` | speeds on the ticket in km/h |
| `police_see_m` | `60` | how near a police car must be to see it, in metres |
| `wanted_if_you_drive_off` | `2` | the wanted level for driving off; `0` lets you get away |
| `wanted_over_mph` | `60` | this far over the limit, you're wanted at once; `0` never |
| `extra_patrols` | `4` | extra police patrols kept driving around near you; `0` for only the game's own |
| `pay_tickets` | `true` | the fine is taken from your cash (then your bank); `false` keeps your money |
| `pull_over_others_every_s` | `90` | police pull over another speeding driver at most this often, in seconds; `0` never |
| `hit_pedestrians` | `true` | police pull you over for hitting someone on foot |
| `wrong_side` | `true` | police pull you over for driving on the wrong side of the road |
| `no_headlights` | `true` | police pull you over for driving at night with your lights off |
| `crashes` | `true` | police pull you over for crashing into another car |
| `stolen_cars` | `true` | a stop in a stolen car is a high-risk stop |
| `wanted_if_stolen` | `3` | the wanted level for driving off or staying in a stolen car |
| `fines` | see above | the fine for each offence, in dollars (speeding goes by how far over) |
| `warning_chance` | `0.25` | how often you get a warning instead of a ticket; `0` never |
| `ticket_texts` | `false` | tickets and warnings also come as a phone text (stays in your save; see above) |
| `speed_sign` | `true` | the speed limit sign next to the map |
| `speed_sign_size` | `1` | the sign's size (`0.5` to `2`) |
| `speed_sign_right`, `speed_sign_up` | `0` | move the sign, in hundredths of the screen height |

Change a value and save the file: VISE reloads the script at once.

## In `vise.log`

Lines start with `sorryofficer: `: what a police car saw, each stop and what
it was for, where the police car parked, the ticket or warning and what you
paid, how the stop ended, other drivers pulled over, the extra patrols coming
and going, the speed limit the sign shows, and whether the car you got into is
marked stolen.

## License

Sorry Officer! is free software under the [GNU General Public License v3.0](LICENSE).
