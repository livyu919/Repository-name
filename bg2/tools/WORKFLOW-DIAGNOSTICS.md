# WorkflowKit investigation on iOS 17.0

The installed package remains rc50. These standalone tools are not packaged.

- `inspect_workflow.m` reads runtime classes, methods, and protocols without starting a shortcut.
- `direct_shortcut.m` defaults to constructing a named descriptor and runner delegate only. `--run` starts one real shortcut and must be used only for an authorized device test.
- `resolve_shortcut.m` is an unsuccessful local-database probe: defaultDatabase was unavailable; WFInitialization with database enabled terminated inside the framework because a directory URL was nil. Do not put this initialization in the worker.

Observed results:

1. WFWorkflowDatabaseRunDescriptor initWithName: constructs successfully without initializing a local database. Secure encoding passed. This does not prove the name resolves remotely.
2. WFWorkflowRunRequest's default presentationMode is 0. Its semantic meaning has not been verified.
3. Calling runWorkflowWithRequest:descriptor:completion: directly returned a WFWorkflowRunningContext but no completion within 25 seconds. The block contract was not verified; this is inconclusive.
4. Using the runner's start entry with runtime-verified WFWorkflowRunnerClientDelegate selectors returned a failure within one second: WFBackgroundShortcutRunnerErrorDomain code 0, cancelled NO. No started callback was received. The error contained no underlying cause.
5. UI tree reads before and after test 4 showed Apelin. Wallpaper changes, transient foreground changes, and Dynamic Island appearance were not visually verified.

6. Explicit initWithInput:presentationMode: using an empty WFContentCollection and the observed default mode 0 also returned WFBackgroundShortcutRunnerErrorDomain code 0, cancelled NO, with no started callback. Changing construction alone did not fix execution. The runSource getter changed from nil to unknown. Calling unableToDecodeInputError directly returns an error object in both constructions; that getter is not proof that input decoding actually failed.

Additional runtime inspection:

- WFWorkflowRunnerClient's implementation image is VoiceShortcutClient.framework, not WorkflowKit.framework. Loading WorkflowKit loads this dependency too.
- The runtime includes WFSpringBoardWorkflowRunnerClient, WFWidgetWorkflowRunnerClient and other entry-specific subclasses. Their existence does not establish that a standalone process may use them successfully.
- WorkflowKit has no standalone executable at its conventional system path on this device; direct file disassembly there is unavailable. No error-producing instruction has yet been inspected.
- A repeat start test with concurrent process-filtered live logging returned the same code 0; the log listener yielded no entries. This is not evidence that the system logged nothing elsewhere.

Next investigation: identify the source of the background-runner error using concurrent live logs during a separately authorized execution test, or inspect the relevant framework implementation. Do not infer a missing entitlement from error code 0, guess private enum meanings, or integrate this route into the worker as working.
