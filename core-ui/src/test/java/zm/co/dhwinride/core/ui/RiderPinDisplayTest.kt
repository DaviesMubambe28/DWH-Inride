package zm.co.dhwinride.core.ui

import org.junit.Assert.assertEquals
import org.junit.Test

class RiderPinDisplayTest {
    @Test
    fun `pickup PIN display masks every entered digit`() {
        assertEquals("––––", maskedPickupPin(""))
        assertEquals("•–––", maskedPickupPin("1"))
        assertEquals("••––", maskedPickupPin("12"))
        assertEquals("••••", maskedPickupPin("1234"))
    }
}
