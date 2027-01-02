struct StateMachineResultWithEffect {
    var result: StateMachineResult

    var effect: NIOHTTP2ConnectionStateChange?
}
