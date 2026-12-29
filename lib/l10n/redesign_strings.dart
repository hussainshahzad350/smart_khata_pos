// Generated from app_en.arb by tool/generate_redesign_strings.py.
// English only; no localization runtime dependency.
abstract final class R {
  static const cashAvailable = "Cash available";
  static const salesToday = "Sales today";
  static const profitToday = "Profit today";
  static const stockAtCost = "Stock at cost";
  static const sell = "Sell";
  static const buy = "Buy";
  static const recentActivity = "Recent activity";
  static const seeAll = "See all";
  static const noActivity =
      "No activity yet. Record your first sale or purchase.";
  static const searchProducts = "Search products";
  static const searchHint = "Search or tap a recent item to start.";
  static const recentlyUsed = "Recently used";
  static const outOfStock = "Out of stock";
  static const lowStock = "Low stock";
  static const reviewSale = "Review sale";
  static const reviewPurchase = "Review purchase";
  static const confirmSale = "Confirm sale";
  static const confirmPurchase = "Confirm purchase";
  static const backToEdit = "Back to edit";
  static const collect = "Collect";
  static const pay = "Pay";
  static const belowCost = "Some prices are below cost";
  static const continueAnyway = "Continue anyway";
  static const saleSaved = "Sale saved";
  static const purchaseSaved = "Purchase saved";
  static const shareReceipt = "Share receipt";
  static const newSale = "New sale";
  static const newPurchase = "New purchase";
  static const done = "Done";
  static const extras = "Extras";
  static const history = "History";
  static const all = "All";
  static const sales = "Sales";
  static const purchases = "Purchases";
  static const cash = "Cash";
  static const stock = "Stock";
  static const noRecords = "No records yet";
  static const filteredEmpty = "Nothing matches these filters";
  static const clearFilters = "Clear filters";
  static const posted = "Posted";
  static const cancelled = "Cancelled";
  static const viewReceipt = "View receipt";
  static const cancelEntry = "Cancel entry";
  static const keep = "Keep";
  static const entryCancelled = "Entry cancelled";
  static const receipt = "Receipt";
  static const share = "Share";
  static const shareAsText = "Share as text";
  static const paidInCash = "Paid in cash";
  static const thankYou = "Thank you";
  static const total = "Total";
  static const retry = "Retry";
  static const saving = "Saving…";
  static const productName = "Product name";
  static const codeOptional = "Code (optional)";
  static const categoryOptional = "Category (optional)";
  static const defaultSalePrice = "Default sale price (PKR)";
  static const freight = "Freight (PKR)";
  static const freightLabel = "Freight";
  static const invoiceOptional = "Invoice reference (optional)";
  static const noteOptional = "Note (optional)";
  static const moreDetails = "More details";
  static const quantityPieces = "Quantity (pieces)";
  static const price = "Price (PKR)";
  static const costPerPiece = "Cost (PKR)";
  static const hideProfit = "Hide profit";
  static const showProfit = "Show profit";
  static const productsError = "Could not load products.";
  static const recordsError = "Could not load records.";
  static const entryError = "Could not load entry.";
  static const receiptError = "Could not load receipt. Retry";
  static const shareError = "Could not share receipt. Retry.";
  static const preferenceError = "Could not save preference. Retry.";
  static const required = "Required";
  static const reason = "Cancellation reason";
  static const viewCancellation = "View cancellation";
  static const viewOriginal = "View original entry";
  static const paymentCash = "Payment: Cash";
  static const addProduct = "Add product";
  static const noMatches = "No matching products.";
  static const decreaseQuantity = "Decrease quantity";
  static const increaseQuantity = "Increase quantity";
  static const saleError = "Sale wasn't saved. Your details are still here.";
  static const purchaseError =
      "Purchase wasn't saved. Your details are still here.";
  static const cancelError =
      "Entry wasn't cancelled. Your reason is still here. Retry.";
  static const productError =
      "Product was not saved. Check its code and retry.";
  static const nameRequired = "Enter a product name.";
  static const checkingCash = "Checking cash";
  static const addAProduct = "Add a product";
  static const freightRequired = "Enter freight amount";
  static const amountRange = "Enter amounts within the supported range";
  static const sale = "Sale";
  static const purchase = "Purchase";
  static const openingStock = "Opening stock";
  static const investment = "Investment added";
  static const income = "Other income";
  static const withdrawal = "Owner withdrawal";
  static const stockLoss = "Stock loss";
  static const cashAdjustment = "Cash adjustment";
  static const expense = "Expense";
  static const cancellation = "Cancellation";
  static const detailTitle = "Transaction detail";
  static const saleConsequence =
      "The sale will be reversed and the items returned to stock.";
  static const cancelConsequence = "The entry will be reversed.";
  static String pieces(int count) => count == 1 ? "1 piece" : "$count pieces";
  static String items(int count) => count == 1 ? "1 item" : "$count items";
  static String productsCount(int count) =>
      count == 1 ? "1 product" : "$count products";
  static String lowStockCount(int count) =>
      count == 1 ? "1 item low on stock" : "$count items low on stock";
  static String inStock(int count) => "In stock $count";
  static String stockError(String pieces) => "Only $pieces in stock";
  static String lastCost(String amount) => "Last cost $amount";
  static String remove(String name) => "Remove $name";
  static String removed(String name) => "$name removed";
  static String newProduct(String name) => "Add '$name' as new product";
  static String fixQuantity(String name) => "Fix quantity for $name";
  static String enterPrice(String name) => "Enter price for $name";
  static String enterCost(String name) => "Enter cost for $name";
  static String cashGuard(String amount) =>
      "Not enough cash. Available $amount";
  static String receiptTitle(String number) => "Receipt $number";
  static String cancelTitle(String type) => "Cancel this $type?";
  static String onlyLatest(String number) =>
      "Only the latest entry can be cancelled. Cancel $number first.";
  static String goTo(String number) => "Go to $number";
  static String invoice(String reference) => "Invoice reference: $reference";
  static String note(String note) => "Note: $note";
  static String backupOverdue(int count) =>
      "Backup overdue. Last backup $count days ago";
  static const noBackup = "Backup overdue. No backup yet";
  static const homeError = "Couldn't load your shop figures.";
  static const dateRange = "Date range";
  static const hiddenProfit = "••••";
  static String quantityPrice(int quantity, String amount) =>
      "$quantity × $amount";
  static String namedQuantity(String name, int quantity) => "$name x $quantity";
  static String cancelledRecord(String type) => "$type cancelled";
  static const stockSuffix = " · Low stock";
  static String countedCash(String time) => "Counted cash, $time";
  static String reverses(String time, String type) => "Reverses $time $type";
  static String itemTime(String items, String time) => "$items, $time";
  static const undo = "Undo";
  static const investmentNoun = "investment";
  static const receiptLoadError = "Could not load receipt.";
  static String totalText(String amount) => "Total $amount";
  static const quantityShort = "Qty";
  static const returnOrReverse = "Return / Reverse";
  static const returnItems = "Return items";
  static const returnToStock = "Return to stock";
  static const returnedToStock = "Returned to stock";
  static const damagedLoss = "Damaged / Loss";
  static const partiallyReturned = "Partially returned";
  static const returned = "Returned";
  static const cashRefund = "Cash refund";
  static const confirmReturn = "Confirm return";
  static const confirmReverse = "Reverse entry";
  static const returnReason = "Return reason";
  static const reversalReason = "Reversal reason";
  static const returnSaved = "Return saved";
  static const entryReversed = "Entry reversed";
  static const returnError =
      "Return wasn't saved. Your details are still here. Retry.";
  static const reverseError =
      "Entry wasn't reversed. Your reason is still here. Retry.";
  static const returnAll = "Return all";
  static const clearSelection = "Clear";
  static const selectReturnQtyHint = "Select at least 1 piece to return.";
  static const saleReturnPolicyHint =
      "Opened-box phone buybacks belong in + Buy. For exchanges, record a return then a new sale.";
  static const supplierRefundHint =
      "Supplier refund will be added to cash available.";
  static const purchaseReturnNoneInStock = "0 in stock — already sold";
  static const purchaseReturnNoStockBanner =
      "No unsold stock currently available to return from this purchase.";
  static const cashBefore = "Cash before";
  static const cashImpact = "Reversal impact";
  static const cashAfter = "Cash after";
  static const stockToRemove = "Stock to remove";
  static const alreadyReturned = "Already returned";
  static String returnSaleTitle(String number) => "Return items · $number";
  static String returnPurchaseTitle(String number) =>
      "Return purchase · $number";
  static String reverseTitle(String type) => "Reverse this $type?";
  static String viewOriginalNumber(String number) => "View original $number";
  static String reasonDetail(String reason) => "Reason: $reason";
  static String linkedReturnsCount(int count) => "Linked returns ($count)";
  static String purchaseReturnCappedStock(int count, String sold) =>
      "Only $count in stock — $sold already sold";
  static String soldReturnSummary(int quantity, String remaining) =>
      "Sold $quantity · $remaining returnable";
  static String soldReturnedSummary(
    int quantity,
    String returned,
    String remaining,
  ) => "Sold $quantity · Returned $returned · $remaining left";
  static String boughtReturnSummary(int quantity, String remaining) =>
      "Bought $quantity · $remaining returnable";
  static String boughtReturnedSummary(
    int quantity,
    String returned,
    String remaining,
  ) => "Bought $quantity · Returned $returned · $remaining left";
  static const trackingMode = "Tracking";
  static const trackingLockedNote =
      "Tracking mode can't be changed after stock movements.";
  static const scanImei = "Scan IMEI";
  static const addImei = "+ IMEI";
  static const imeiButton = "IMEI";
  static const addImeiTitle = "Add IMEI";
  static const addAction = "Add";
  static const addMoreImeis = "Add more";
  static const addImei2 = "+ IMEI 2";
  static const editImei2 = "IMEI 2";
  static const imei2Label = "IMEI 2 (optional)";
  static const conditionLabel = "Condition";
  static const ptaStatusLabel = "PTA status (optional)";
  static String imeiScannedCount(int count) => "$count scanned";
  static const imeiValid = "Valid IMEI";
  static const imeiInvalidBoxPack = "Invalid IMEI checksum for Box Pack.";
  static const imeiInvalidUsedWarning = "IMEI checksum warning on Used phone.";
  static const useAnyway = "Use anyway";
  static const duplicateImeiSession = "Already scanned in this list.";
  static const duplicateImeiInStock = "IMEI is already in stock.";
  static const enterImeiManual = "Enter 15-digit IMEI";
  static String imeiDigitsCount(int count) => "$count/15 digits";
  static const cameraUnavailable =
      "Camera unavailable. Enter the 15-digit IMEI below.";
  static const toggleFlash = "Toggle flash";
  static const selectImeisToSell = "Select IMEI units to sell";
  static const selectImeisToLose = "Select IMEI units";
  static const inStockImeis = "In-stock IMEI units";
  static const noInStockImeis = "No IMEI units in stock.";
  static const imeiNotFound = "No in-stock phone found for that IMEI.";
  static const returnReasonOther = "Specify return reason";
  static const saleProfitLabel = "Profit";
  static const saleCostLabel = "Cost";
  static String unitsCount(int count) => count == 1 ? "1 unit" : "$count units";
}
