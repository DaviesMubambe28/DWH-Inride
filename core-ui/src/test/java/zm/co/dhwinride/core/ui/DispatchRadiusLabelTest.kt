package zm.co.dhwinride.core.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test
import zm.co.dhwinride.core.ui.passenger.dispatchRadiusLabel

class DispatchRadiusLabelTest {
    @Test fun `dispatch radius renders a concrete value and unit`() {
        val label = dispatchRadiusLabel(400)
        assertEquals("400 m", label)
        assertFalse(label.equals("distance", ignoreCase = true))
    }

    @Test(expected = IllegalArgumentException::class)
    fun `missing dispatch radius cannot leak as a placeholder`() {
        dispatchRadiusLabel(0)
    }
}
