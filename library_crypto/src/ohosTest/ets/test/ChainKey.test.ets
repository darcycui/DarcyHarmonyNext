import { describe, it, expect } from '@ohos/hypium'
import { HexUtil } from 'static_library_common'
import { ChainKey, MessageContentCipher } from '../../../../Index'
import { MessageKey } from '../../../main/ets/x3dh/model/MessageKey'

const PC_SENDING_CHAIN_KEY_HEX: string =
  '638f13f397c150ed67a4eb3fdd4b5198c349cbfc8be253147a120657d13fb81b'
const RECEIVING_CHAIN_KEY_HEX: string =
  '38b6d92269f909607b1b65130b6adf79f1424e43f0c90de878ebd93911bf8e42'
const PC_TO_HARMONY_MSG_ID: string = 'msg_3ba20117e3994000a99038209fb466c4'
const PC_TO_HARMONY_CIPHERTEXT_HEX: string =
  '3b39de266f0365bc5ddd9526ebed58614d31a2f7b29932a00413c0499b4f291e389489f450627b5466090ae5d5d06e92c65b9762566d05db4c'

export default function chainKeyTest() {
  describe('ChainKeyTest', () => {
    it('getMessageKeyTriple_matchesKmpVector_forMsg3SendingChainKey', 0, () => {
      const chainKey = new ChainKey(HexUtil.hexToBytes(PC_SENDING_CHAIN_KEY_HEX), 1)
      const triple = chainKey.getMessageKeyTriple()
      expect(HexUtil.bytesToHex(triple[0]))
        .assertEqual('052f6baab23d18523b8917f4ede50bfed956a3f4dc3e79eaebf76125ee0a2ed9')
      expect(HexUtil.bytesToHex(triple[1]))
        .assertEqual('94703a74814d48758b1d7b4876c0cc710eb55f59406c864b2e90d7411a7d092c')
      expect(HexUtil.bytesToHex(triple[2]))
        .assertEqual('15433a53f2587beb7fff1270')
    })

    it('getMessageKeyTriple_matchesKmpVector_forReceivingChainKey', 0, () => {
      const chainKey = new ChainKey(HexUtil.hexToBytes(RECEIVING_CHAIN_KEY_HEX), 2)
      const triple = chainKey.getMessageKeyTriple()
      expect(HexUtil.bytesToHex(triple[0]))
        .assertEqual('2f74b27576683d348110ccb72a7a8a6dd35347d4200855f7bfc99ad232e076c1')
      expect(HexUtil.bytesToHex(triple[1]))
        .assertEqual('626672e3b6ec0deef146ade297b464f661e9b6cde511edfdf8de05a593bfcd63')
      expect(HexUtil.bytesToHex(triple[2]))
        .assertEqual('55637154776dae61ebbb2576')
    })

    it('decryptContent_decryptsPcEncryptedMessage_withDerivedTriple', 0, () => {
      const chainKey = new ChainKey(HexUtil.hexToBytes(PC_SENDING_CHAIN_KEY_HEX), 1)
      const triple = chainKey.getMessageKeyTriple()
      const messageKey = new MessageKey(
        3, 4, '1bdcd06cd95348bb4aa59b7d6e0fb0f020e603db29b9c5f7931669b33dbe7000',
        HexUtil.bytesToHex(triple[0]),
        HexUtil.bytesToHex(triple[1]),
        HexUtil.bytesToHex(triple[2]),
        1, 0, '/private')
      const plain = MessageContentCipher.decryptContent(
        PC_TO_HARMONY_CIPHERTEXT_HEX, PC_TO_HARMONY_MSG_ID, messageKey)
      expect(plain).assertEqual('哈哈哈')
    })

    it('getNextChainKey_usesChainKeySeed0x02_andIncrementsIndex', 0, () => {
      const chainKey = new ChainKey(HexUtil.hexToBytes(RECEIVING_CHAIN_KEY_HEX), 2)
      const nextChainKey = chainKey.getNextChainKey()
      expect(HexUtil.bytesToHex(nextChainKey.getKey()))
        .assertEqual('b09deadaa35e1912339bf51d0a1ac6da0e3c5b53092aa2d9bd736eddd0b63c16')
      expect(nextChainKey.getIndex()).assertEqual(3)
    })
  })
}
