BIKE JOUST - trainer bridge

trainer_bridge.py reads power and cadence from a smart trainer (a Wahoo
KICKR here) over Bluetooth LE and passes them to the game. It uses the
standard Cycling Power service, so no Wahoo driver or app is needed.

BEFORE YOU START
  - Close Zwift and the Wahoo app, on this PC and on your phone. A
    trainer accepts very few Bluetooth connections at a time, and one of
    those apps holding it will hide it from the bridge.
  - Plug the trainer in and turn the pedals once to wake it.
  - Python 3 with the "bleak" package is needed (one time):
        python -m pip install bleak

TO RUN
  1. Open a terminal in this folder and start the bridge:
        python trainer_bridge.py
     It scans, lists the trainers it finds, connects to the one whose
     name contains KICKR, and prints watts and cadence once a second.
  2. Start the game and press T to switch to trainer mode. The HUD shows
     the connection state, watts and cadence.
  3. Stop the bridge with Ctrl+C.

  The bridge and the game can be started in either order, and the bridge
  reconnects by itself if the link drops.

OPTIONS
  --list            scan and list trainers, then exit
  --name TEXT       connect to the device whose name contains TEXT
  --address ADDR    connect to the device with this Bluetooth address
  --simulate        no Bluetooth: send made-up power and cadence, to test
                    the game side without a trainer

FILES
  trainer_bridge.py      the bridge
  trainer_services.txt   written on the first connection of each run:
                         every service and characteristic the trainer
                         offers (tells us whether resistance control,
                         Fitness Machine 0x1826, is available)

HOW IT TALKS TO THE GAME
  UDP datagrams to 127.0.0.1:47800, one JSON object each:
      {"power_w": 212, "cadence_rpm": 87.4, "connected": true}
  Sent at every trainer update and repeated every 0.25 s. The game
  treats anything older than 1.5 s as a lost connection.

IF IT FINDS NOTHING
  - Is Bluetooth on in Windows settings?
  - Is another app or device still connected to the trainer?
  - Try  python trainer_bridge.py --list  to see what is advertising.
