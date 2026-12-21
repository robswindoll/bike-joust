BIKE JOUST - milestone 1: rideable bike on a practice field

TO RUN
  1. Unzip this folder somewhere, e.g. Documents\bike-joust
  2. Start Godot. In the Project Manager click Import, pick the
     project.godot file in this folder, then Import & Edit.
  3. Press F5 (or the Play button, top right) to run.

CONTROLS
  Gamepad   left stick: steer        RT: pedal      LT: brake
            right stick: shift weight (left/right, forward/back)
            LB / RB: assist down/up  Y: reset       B: sideways test bump
            X: toggle manual steering
  Keyboard  A/D steer   W pedal   S or Space brake
            Q/E shift weight left/right   I/K forward/back
            [ ] assist   R reset   B bump   M manual steering   Esc quit
  (PS3 pad in Xbox mode: Y = triangle, B = circle, X = square.)

FILES
  scripts/bike_model.gd    the physics. All tunable numbers are at the top.
  scripts/rider_input.gd   gamepad + keyboard -> model inputs
  scripts/bike.gd          placeholder bike and rider, posed from the model
  scripts/chase_camera.gd  follow camera
  scripts/hud.gd           readout, assist slider
  scripts/main.gd          builds the field and wires it together

NOT IN YET
  Lance, opponent, collisions with the barrier and cones, real art.
