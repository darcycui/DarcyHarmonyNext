import decryptImplTest from './DecryptImplTest.test';
import stompFrameTest from './StompFrame.test';
import stompDestinationsTest from './StompDestinations.test';
import stompCipherUtilTest from './StompCipherUtil.test';
import stompTimeUtilTest from './StompTimeUtil.test';
import stompMessageTest from './STOMPMessage.test';
import localUnitTest from './LocalUnit.test';

export default function testsuite() {
  localUnitTest();
  decryptImplTest();
  stompFrameTest();
  stompDestinationsTest();
  stompCipherUtilTest();
  stompTimeUtilTest();
  stompMessageTest();
}