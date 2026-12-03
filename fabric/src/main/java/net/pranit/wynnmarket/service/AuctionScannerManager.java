package net.pranit.wynnmarket.service;

import com.wynnventory.model.container.TrademarketContainer;
import com.wynnventory.model.item.trademarket.TrademarketListing;
import net.minecraft.client.MinecraftClient;
import net.minecraft.client.gui.screen.Screen;
import net.minecraft.client.gui.screen.ingame.HandledScreen;
import net.pranit.wynnmarket.WynnMarket;

import java.util.Random;

public enum AuctionScannerManager {
    INSTANCE;

    private static final int TICKS_UNTIL_SCAN = 20;

    private final ScanHeartbeat heartbeat = new ScanHeartbeat();
    private final Random random = new Random();
    private boolean loggedMarketOpen;
    private int tickScanCounter = -1;
    private boolean scanLock;
    private int tickResetCounter = nextResetTicks();
    private AuctionScanner auctionScanner = new AuctionScanner();

    // Navigation to the trade market (accepting resource packs, connecting, clicking through
    // menus) is done manually by the player/operator. This class only reacts once the trade
    // market screen is actually open -- it does not drive the client there itself.
    public void tick() {
        MinecraftClient client = MinecraftClient.getInstance();
        boolean marketOpen = isTradeMarketScreen(client.currentScreen);
        logMarketTransition(marketOpen);

        if (!marketOpen) return;
        tickResetCounter--;
        runScheduledScan();
        if (tickResetCounter <= 0 && !scanLock) {
            WynnMarket.LOGGER.info("event=afk_reset action=close_market_screen");
            if (client.currentScreen != null) client.currentScreen.close();
            resetScanner();
            tickResetCounter = nextResetTicks();
        }
    }

    private void runScheduledScan() {
        if (tickScanCounter < 0) return;
        if (--tickScanCounter > 0) return;
        scanLock = true;
        tickScanCounter = -1;
        try {
            WynnMarket.LOGGER.info("event=scan_started");
            AuctionScanner.ScanResult result = auctionScanner.scan();
            if (!result.valid()) {
                WynnMarket.LOGGER.warn("event=scan_invalid reason=trade_market_screen_changed");
                return;
            }
            TrademarketListing[] newListings = result.newListings();
            auctionScanner.printTradeMarketListings("currPage", newListings);
            heartbeat.emit();
            DynamoDbListingWriter.sendListingsToDynamoDb(newListings);
        } finally {
            scanLock = false;
        }
    }

    public void scheduleScan() {
        if (!scanLock && isTradeMarketScreen(MinecraftClient.getInstance().currentScreen)) {
            tickScanCounter = TICKS_UNTIL_SCAN;
        }
    }

    private boolean isTradeMarketScreen(Screen screen) {
        return screen instanceof HandledScreen<?> handledScreen
            && TrademarketContainer.matchesTitle(handledScreen.getTitle().getString());
    }

    private void resetScanner() {
        auctionScanner = new AuctionScanner();
        tickScanCounter = -1;
    }

    private void logMarketTransition(boolean marketOpen) {
        if (marketOpen != loggedMarketOpen) {
            WynnMarket.LOGGER.info("event=market_screen_{}", marketOpen ? "opened" : "closed");
            loggedMarketOpen = marketOpen;
            if (marketOpen && tickScanCounter < 0) {
                tickScanCounter = TICKS_UNTIL_SCAN;
            }
        }
    }

    private int nextResetTicks() {
        return random.nextInt(2 * 60 * 20) + (2 * 60 * 20);
    }
}
