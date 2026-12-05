import decryptImplTest from './DecryptImplTest.test';
import stompFrameTest from './StompFrame.test';
import stompDestinationsTest from './StompDestinations.test';
import stompCipherUtilTest from './StompCipherUtil.test';
import localUnitTest from './LocalUnit.test';

export default function testsuite() {
  localUnitTest();
  decryptImplTest();
  stompFrameTest();
  stompDestinationsTest();
  stompCipherUtilTest();
}