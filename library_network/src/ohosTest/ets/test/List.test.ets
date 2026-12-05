import abilityTest from './Ability.test';
import stompClientTest from './StompClient.test';

export default function testsuite() {
  abilityTest();
  stompClientTest();
}