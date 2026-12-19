package com.control4free.controller

/**
 * What the update brought. Raise [ID] and rewrite [items] when a release has something worth telling;
 * every user then sees the message once, the first time they open the app after updating.
 * A new install sees the in-game tutorial instead.
 */
object WhatsNew {
    const val ID = 1
    private const val SEEN_KEY = "whatsNewSeen"
    private const val TUTORIAL_KEY = "tutorialSeen"

    /** Title to text, in the current interface language. */
    fun items(): List<Pair<String, String>> = listOf(
        tr("Подсветка DualShock 4", "DualShock 4 light bar") to
            tr("Свечение сверху экрана цветом вашего контроллера на PS4, как у настоящего геймпада. Выключается в настройках.",
                "A glow at the top of the screen in your controller's PS4 color, like the real pad. Can be turned off in Settings."),
        tr("Сенсорная камера", "Touch camera") to
            tr("Проведите пальцем по правой части экрана свободным местом, и камера повернётся. Настройки: «⋯» → «Сенсорная камера».",
                "Swipe a finger on the free area of the right side of the screen to look around. Settings: \"⋯\" → \"Touch camera\"."),
        tr("Вибрация", "Vibration") to
            tr("Выключатель вибрации теперь отключает и отдачу из игры.", "The vibration switch now also turns off the game's rumble."),
        tr("Гироскоп", "Gyroscope") to
            tr("Исправлена вертикаль: верх телефона к себе это вверх, от себя это вниз.", "Fixed the vertical axis: top edge toward you is up, away is down."),
        tr("Обновления в приложении", "In-app updates") to
            tr("Новые версии приходят прямо сюда: приложение само сообщит и установит. Проверить вручную: Настройки → Общие → Обновления.",
                "New versions come straight here: the app tells you and installs them. Check manually: Settings → General → Updates."),
    )

    /** True once, on the first start after an update. A new install is marked as seen without a message. */
    fun shouldShow(): Boolean {
        if (Prefs.isFreshInstall && !Prefs.has(SEEN_KEY)) {
            Prefs.putString(SEEN_KEY, ID.toString())
            return false
        }
        return (Prefs.string(SEEN_KEY)?.toIntOrNull() ?: 0) < ID
    }

    fun markSeen() = Prefs.putString(SEEN_KEY, ID.toString())

    val tutorialPending: Boolean get() = !Prefs.bool(TUTORIAL_KEY, false)
    fun markTutorialSeen() = Prefs.putBool(TUTORIAL_KEY, true)
}
