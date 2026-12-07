# Keyboard controls

In the default firmware keyboard mode, hold **Shift** to charge a star and
release it to throw. Shift works while holding an arrow key to move or
**Open Apple** to jump. **Control**, **X**, and **Option** (Solid Apple) also
charge the star. Shift is useful on keyboards that lack a Solid Apple key.

The firmware reports one ordinary key at a time. Use Shift to move and
charge together, or press **Space** on the island map to start in raw ADB
mode. Raw ADB tracks the arrows, **Z** for jump, and **X** for star
independently. Press **Escape** to return to firmware keyboard mode.

Return and Tab act as Start and Select. On the title and map, jump also
acts as Start, and the star control acts as Select. On the initial title,
**M** supplies both Start and Select to open the music sampler.
[Music sampler controls](SOUND_TEST_010.md)

## How modifier keys are read

Firmware mode reads bits 0 and 1 of the keyboard modifier register
(`$C025`) for Shift and Control. Both modifiers charge the star because the
IIgs can report Control as Shift while an arrow key repeats.
[Apple IIgs Hardware Reference, figure 6-6](https://downloads.reactivemicro.com/Apple%20II%20Items/Documentation/Manuals/IIgs/IIgs%20Hardware%20Reference.pdf)
[Apple IIgs Technical Note 58](https://apple2.gs/technotes/tn-iigs-058/)

Raw ADB mode reads press and release events from a keyboard at the standard
ADB address of 2. While raw mode is active, the game disables firmware
keyboard polling. Escape restores it.

The KEGS replay exercises the raw ADB gameplay path with keyboard events.
The modifier behavior in Technical Note 58 can be checked on a physical IIgs.
[Run the replay](development.md#measuring-performance)
