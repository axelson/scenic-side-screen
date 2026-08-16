`mix compile --warnings-as-errors && mix firmware && mix upload 192.168.1.6`

## Updating own libraries

`MIX_TARGET=rpi3 mix deps.update_mine`

Updates all owned GitHub and path dependencies (govee, piano_ex, pomodoro, play, etc.) in one command.

## Notes
Fw.SleepAll

