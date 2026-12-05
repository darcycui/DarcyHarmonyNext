import { describe, it, expect } from '@ohos/hypium'
import ChatState from '../main/ets/pages/main/chat/state/ChatState'
import ChatReducer from '../main/ets/pages/main/chat/reducer/ChatReducer'

export default function chatReducerTest() {
  describe('chatReducerSocket', () => {
    it('set_socket_connected_should_toggle_state', 0, () => {
      const state: ChatState = new ChatState()
      const reducer: ChatReducer = new ChatReducer()
      expect(state.socketConnected).assertFalse()
      reducer.setSocketConnected(state, true)
      expect(state.socketConnected).assertTrue()
      reducer.setSocketConnected(state, false)
      expect(state.socketConnected).assertFalse()
    })
  })
}
