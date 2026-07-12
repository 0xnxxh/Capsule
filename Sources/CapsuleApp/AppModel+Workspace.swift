extension AppModel {
    func cancelCurrentOperation() async {
        if destination == .localRuntime {
            await cancelLocalRuntimeOperation()
            await cancelLocalRuntimeResources()
            return
        }
        if activeRemoteCommandRequest != nil {
            await cancelActiveRemoteCommand()
        }
        if activeRemoteDockerRequest != nil {
            await cancelRemoteDocker()
        }
    }
}
