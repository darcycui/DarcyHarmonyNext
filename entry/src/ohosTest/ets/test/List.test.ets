import abilityTest from './Ability.test';
// library_crypto（HAR）的仪器化测试套件：HAR 无法独立运行仪器化测试，故由宿主 HAP（entry）聚合执行
import transformCryptoUtilTest from 'library_crypto/src/ohosTest/ets/test/TransformCryptoUtil.test';
import testDHExchangeUtil from 'library_crypto/src/ohosTest/ets/test/ECCExchangeUtil.test';
import testMessageCipher from 'library_crypto/src/ohosTest/ets/test/MessageCipher.test';
import messageContentCipherTest from 'library_crypto/src/ohosTest/ets/test/MessageContentCipher.test';
import chainKeyTest from 'library_crypto/src/ohosTest/ets/test/ChainKey.test';
// static_library_common 的仪器化测试：系统 API 在本地单测中是桩实现
import hashUtilTest from 'static_library_common/src/ohosTest/ets/test/HashUtil.test';
import arrayUtilTest from 'static_library_common/src/ohosTest/ets/test/ArrayUtil.test';
import base64UtilTest from 'static_library_common/src/ohosTest/ets/test/Base64Util.test';
// library_network（HAR）的仪器化测试套件：真实 WS/HTTP 依赖真机或模拟器，由宿主 HAP（entry）聚合执行
import stompClientTest from 'library_network/src/ohosTest/ets/test/StompClient.test';
import stompCipherUtilInstrumentedTest from 'library_network/src/ohosTest/ets/test/StompCipherUtil.test';
// entry 聊天 STOMP 编解码仪器化测试：真实加解密 API 在本地单测中为桩实现
import chatSocketCodecTest from './ChatSocketCodec.test';

export default function testsuite() {
  // abilityTest();
  // transformCryptoUtilTest();
  // testDHExchangeUtil();
  // testMessageCipher();
  // hashUtilTest();
  // arrayUtilTest();
  // base64UtilTest();
  chainKeyTest();
  messageContentCipherTest();
  stompCipherUtilInstrumentedTest();
  stompClientTest();
  chatSocketCodecTest();
}