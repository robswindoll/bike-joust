BIKE JOUST - milestone 1.5: rideable bike with individual pedals and crashes

TO RUN
  1. Unzip this folder somewhere, e.g. Documents\bike-joust
  2. Start Godot. In the Project Manager click Import, pick the
     project.godot file in this folder, then Import & Edit.
  3. Press F5 (or the Play button, top right) to run.

CONTROLS
  Gamepad   left stick: steer
            LT: left foot            RT: right foot
            LB: front brake          RB: rear brake
            right stick: shift weight (left/right, forward/back)
            D-pad left/right: assist down/up
            Y: reset   B: sideways test bump   X: toggle manual steering
  Keyboard  A/D steer   Z left foot   X right foot
            Space front brake   S rear brake
            Q/E shift weight left/right   I/K forward/back
            [ ] assist   R reset   B bump   M manual steering   Esc quit
  (PS3 pad in Xbox mode: Y = triangle, B = circle, X = square.)

  Pedalling: each foot only drives on its own downstroke, so alternate
  the triggers. The HUD shows which foot can push. Pushing a foot while
  its pedal is rising rumbles the gamepad on that side and flags it on
  the HUD (so holding both triggers still drives, but buzzes).

FILES
  scripts/bike_model.gd    the physics. All tunable numbers are at the top.
  scripts/rider_input.gd   gamepad + keyboard -> model inputs
  scripts/bike.gd          placeholder bike and rider, posed from the model;
                           crash bodies. Crash tuning numbers are at the top.
  scripts/chase_camera.gd  follow camera
  scripts/hud.gd           readout, assist slider
  scripts/main.gd          builds the field and wires it together

NOT IN YET
  Lance, opponent, collisions with the barrier and cones, real art.
  After a crash the rider is one rigid body (no ragdoll yet).
