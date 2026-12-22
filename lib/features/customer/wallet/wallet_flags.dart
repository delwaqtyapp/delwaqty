/// Customer wallet switches.
///
/// The wallet screen itself stays on: balance, history and the drawer entry
/// are not behind anything here. This file governs one thing only - whether a
/// customer can put money in.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Top-up (شحن الرصيد) is hidden until the wallet can be spent.
///
/// Nothing in the app debits the wallet: `wallet_pay` is called from
/// `WalletRepositoryImpl.pay`, which has no call site, and checkout draws a
/// single cash tile because the trial is cash-only (owner decision). So the
/// top-up flow takes real money by InstaPay or Vodafone Cash, the owner
/// confirms it, and the balance lands where no screen can spend it - money
/// taken for something the app cannot deliver.
///
/// The entries are hidden rather than disabled: an absent tile is honest, a
/// greyed one invites a question and answers nothing. The page, the flow and
/// the repository stay in place for the wallet-accounting follow-up.
///
/// Set true in the same change that lands the wallet debit; the entry returns
/// everywhere with no other edit. That change must also: correct faqAnswer4
/// (it promises instant credit, but top-up is a manual owner review),
/// restore the wallet sentence in tosSection4Body (removed while no screen
/// could spend a balance), and lift the server-side customer refusal in
/// create_topup_request.
const bool kWalletTopUpEnabled = false;

/// [kWalletTopUpEnabled] as a provider, so a test can prove both branches:
/// the default is the flag above, and an override renders the entry back.
final walletTopUpEnabledProvider = Provider<bool>((_) => kWalletTopUpEnabled);
