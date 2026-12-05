import decryptImplTest from './DecryptImplTest.test';
import stompFrameTest from './StompFrame.test';
import localUnitTest from './LocalUnit.test';

export default function testsuite() {
  localUnitTest();
  decryptImplTest();
  stompFrameTest();
}