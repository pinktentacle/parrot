# parrot

A cockatoo on its perch by the window, and a teacher at the little table:
you at the microphone, a whistler, a piano, a drummer, or the sounds of
the house (the telephone, the doorbell, the microwave, the kettle, a
door). Press K2 and the teacher plays while the parrot listens, its crest
up; what it hears goes into its memory, sixteen seconds of tape. Press K3
and it talks: it says what it heard, sewn back together out of small
pieces of its memory, more or less faithfully, more or less in another
order. Play together and it sings along with whatever the teacher plays,
using the pieces it knows: a drum beat answered with bits of a whistled
tune, a whistle answered by the piano.

![a lesson: the piano plays, the parrot listens](screenshots/lesson.png)
![it talks: the thread runs from the place on its tape it is following up to its beak](screenshots/talk.png)
![its memory: each lesson, who taught it, where it has been forgotten](screenshots/memory.png)

## Install

- **norns-js**: open the scripts store (the bag button, top right), find it on the *made for
  norns-js* shelf, press **get**, then **restart** when the page asks.
- **norns**: in maiden, `;install https://github.com/pinktentacle/parrot`,
  then SYSTEM > RESTART once so its engine is loaded.

To teach it with your voice or an instrument, it needs the audio input:
on norns, plug in; in norns-js, turn the input on (the gear, or the
*turn the input on* button the page shows) and let the browser use the
microphone.

## Play

| | |
|---|---|
| E1 | the teacher: you (the microphone), the whistler, the piano, the drummer, the house |
| K2 | a lesson: the teacher plays something and the parrot listens. With the microphone, hold K2 while you sing or play (up to eight seconds) |
| K3 | it talks (K3 again: it stops) |
| E2 | faithful or fanciful |
| E3 | how much it talks: slowly and seldom, or a chatterbox |
| K1 + K2 | play together: the teacher plays on and on, the parrot joins in |
| K1 + K3 | it repeats the last thing it learned, as it heard it |
| K1 + E1 | page: the room, the memory |

**The memory page** shows the tape in four rows of four seconds: each
lesson with the sign of who taught it and how loud it was, the head where
the next lesson will go, and the place it is following when it talks.
E2 chooses a lesson, K3 has it said, K2 forgets it, K1 + K2 twice forgets
everything.

## How it plays

**Lessons** are written one after the other round the tape, the newest
over the oldest, as on a tape loop: when the sixteen seconds are full, a
new lesson makes it forget the oldest. Teach it the same thing several
times (*a lesson is: the same again*) and it says that more often, as a
parrot does.

**Faithful or fanciful.** Faithful, it says a whole lesson as it heard
it, made only of that lesson's own pieces. The further you turn E2, the
more it picks words out of its lessons (a word is a stretch of sound
between silences), puts them in another order, says one twice, cuts one
short, says it faster, slower, higher or lower, takes its pieces from
anything it knows rather than from that lesson, and leaves more of the
choice of each piece to chance. The pieces get longer too: faithful, a
new one every forty milliseconds; fanciful, every fifth of a second.

**How much it talks**: how fast it speaks (stretched, not sped up: its
pitch stays) and how often it speaks up by itself when nobody asks.

**Playing together.** The teacher plays phrase after phrase (or you play
at the microphone) and the parrot either *sings along*, finding at each
moment the piece of its memory that sounds most like what is playing, or
*answers*, waiting for the phrase to end and saying it back in its own
pieces.

**It remembers** from one day to the next (*it remembers* in the
parameters): its tape and what it knows of it are kept in the script's
data folder after each lesson. Set it to *until it is switched off* and
nothing is kept.

## How it works

The parrot's voice is **Concat2**, the concatenative synthesis UGen by
Nick Collins in sc3-plugins. Its store is the parrot's memory; for every
frame of 256 samples (five milliseconds) of a guiding sound it measures
the loudness, the zero crossings, the brightness and the spectral tilt,
finds the frame of the store that is closest on those four, and plays
from there until the next choice. The guide is the memory itself when
the parrot talks (so faithful, it finds nearly the right pieces in the
right order), the teacher when you play together, the echo of the
teacher's phrase when it answers. *It listens for* sets how much each
feature counts: everything, loudness, brightness or pitch.

Two things Concat2 does not do, the engine does around it. Concat2 can
freeze its store, but frozen it goes on counting its frames, so the
features it keeps no longer lie over the sound they were measured on;
here it is never frozen. Instead its store is fed, sample by sample, from
the memory by a head that goes round only what the memory holds, so the
whole memory is always in it, and a lesson goes in as it is taught. And
the engine keeps, for each frame of the memory, where it last went into
the store, which lets the search be narrowed to the lesson being said:
that is what makes the faithful parrot faithful.

The teachers are synthesized (the drummer plays the 808 kit that comes
with norns): the whistle is a sine with the breath round it, gliding or
tongued; the piano two stiff strings a key, struck an eighth of the way
along; the telephone a clapper between two bells, the doorbell two chime
bars, the kettle a whistle that rises as it boils, the door a stick and
slip through the wood. Each was set to the same loudness, so the parrot
answers all of them alike.

**Its beak** colours its voice: the band a bird's syrinx and tongue give
an imitation, with a nasal peak near 2.3 kHz. *Its pitch* raises or
lowers it.

**Grid** (optional): the top row chooses the teacher (1 to 5), gives a
lesson (7, held for the microphone), plays together (9), makes it talk
(11) or repeat the last (13). Rows 3 to 6 are its tape, 64 steps of a
quarter of a second, lit by what is there: press one and it says what
lies there. Row 7 is how much it talks, row 8 faithful to fanciful.

**MIDI**: each key is one of the words it knows, from C3 up, in the order
they lie on the tape, louder with the velocity. The mod wheel (CC 1) is
faithful to fanciful, CC 2 how much it talks.

## Parameters

- **the parrot**: the teacher, a lesson is (something new, the same
  again), faithful / fanciful, how much it talks, playing together (it
  sings along, it answers), it listens for, it remembers, forget
  everything
- **the sound**: its beak, its pitch, the microphone's gain, the
  teacher's level, the parrot's level, the room, level
- **midi**: device, channel

## Licence

MIT. The engine and the images (drawn by `tools/parrot/scene.py`) are this
script's own. Concat2 is part of sc3-plugins (GPL).
