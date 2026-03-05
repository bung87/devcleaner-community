## App State Machine Module
## Manages the main application state transitions using state_machine_lib

import ./state_machine_lib
import ./native_toolbar
import ./macos_utils
import chronicles

type
  AppState* = enum
    asScan
    asScanning
    asClean

  AppStateEvent* = enum
    aseStartScan
    aseScanComplete
    aseStartClean

  AppStateMachine* = object
    sm*: StateMechine[AppState, AppStateEvent]

proc initAppStateMachine*(sm: var AppStateMachine) =
  ## Initialize the app state machine with transitions and handlers
  sm.sm.init()

  # Define transitions: asScan -> asScanning -> asClean -> asScan
  sm.sm.transition(aseStartScan, asScan, asScanning)
  sm.sm.transition(aseScanComplete, asScanning, asClean)
  sm.sm.transition(aseStartClean, asClean, asScan)

  # Set initial state
  sm.sm.curState = int16(asScan)

  # Add state handlers for toolbar updates
  sm.sm.state(asScanning) do ():
    when defined(macosx):
      updateToolbarButton(tbsScanning)

  sm.sm.state(asClean) do ():
    when defined(macosx):
      updateToolbarButton(tbsClean)
      playCompletionSound()

  sm.sm.state(asScan) do ():
    when defined(macosx):
      updateToolbarButton(tbsScan)

template getState*(machine: AppStateMachine): AppState = AppState(machine.sm.curState)
template sendEvent*(machine: var AppStateMachine, evt: AppStateEvent) = machine.sm.event(evt)
proc trySendEvent*(machine: var AppStateMachine, evt: AppStateEvent): bool = machine.sm.tryEvent(evt)

# Dialog State Machine - manages a single dialog's lifecycle
type
  DialogState* = enum
    dsHidden
    dsVisible
    dsClosing

  DialogEvent* = enum
    deShow
    deClose
    deHide  # Internal event when animation completes

  DialogStateMachine* = object
    sm*: StateMechine[DialogState, DialogEvent]
    anim*: float32  # Animation progress 0.0-1.0

proc initDialogStateMachine*(dsm: var DialogStateMachine) =
  ## Initialize dialog state machine with transitions
  dsm.sm.init()
  dsm.anim = 0.0

  # Define transitions: dsHidden -> dsVisible -> dsClosing -> dsHidden
  dsm.sm.transition(deShow, dsHidden, dsVisible)
  dsm.sm.transition(deClose, dsVisible, dsClosing)
  dsm.sm.transition(deHide, dsClosing, dsHidden)

  # Set initial state
  dsm.sm.curState = int16(dsHidden)

template getDialogState*(dsm: DialogStateMachine): DialogState = DialogState(dsm.sm.curState)
template sendDialogEvent*(dsm: var DialogStateMachine, evt: DialogEvent) = dsm.sm.event(evt)
proc trySendDialogEvent*(dsm: var DialogStateMachine, evt: DialogEvent): bool = dsm.sm.tryEvent(evt)

template isDialogVisible*(dsm: DialogStateMachine): bool = dsm.getDialogState == dsVisible
template isDialogHidden*(dsm: DialogStateMachine): bool = dsm.getDialogState == dsHidden
template isDialogClosing*(dsm: DialogStateMachine): bool = dsm.getDialogState == dsClosing

# Animation speed - could be made configurable per dialog
const DefaultDialogAnimSpeed* = 0.15

proc update*(dsm: var DialogStateMachine, animSpeed: float32 = DefaultDialogAnimSpeed): tuple[shouldDraw: bool, anim: float32] =
  ## Update dialog animation and return whether to draw + current animation value.
  ## This should be called every frame in the draw procedure.
  case dsm.getDialogState
  of dsVisible:
    dsm.anim = min(1.0, dsm.anim + animSpeed)
    return (true, dsm.anim)
  of dsClosing:
    dsm.anim = max(0.0, dsm.anim - animSpeed)
    if dsm.anim <= 0.0:
      dsm.sm.event(deHide)
      return (false, 0.0)
    return (true, dsm.anim)
  of dsHidden:
    dsm.anim = 0.0
    return (false, 0.0)


