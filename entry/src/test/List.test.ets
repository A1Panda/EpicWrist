import localUnitTest from './LocalUnit.test';
import freeParseTest from './FreeParse.test';

export default function testsuite() {
  localUnitTest();
  freeParseTest();
}
