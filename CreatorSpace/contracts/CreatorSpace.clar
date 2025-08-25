;; CreatorSpace - Create. Share. Earn.
;; A decentralized content creation and monetization platform
;; Features: Content publishing, subscriber payments, creator rewards

;; ===================================
;; CONSTANTS AND ERROR CODES
;; ===================================

(define-constant ERR-NOT-AUTHORIZED (err u70))
(define-constant ERR-CONTENT-NOT-FOUND (err u71))
(define-constant ERR-CREATOR-NOT-FOUND (err u72))
(define-constant ERR-ALREADY-SUBSCRIBED (err u73))
(define-constant ERR-SUBSCRIPTION-EXPIRED (err u74))
(define-constant ERR-INSUFFICIENT-PAYMENT (err u75))

;; Contract constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant PLATFORM-FEE u300) ;; 3% platform fee
(define-constant MIN-SUBSCRIPTION-PRICE u500000) ;; 0.5 STX minimum
(define-constant SUBSCRIPTION-DURATION u4320) ;; ~30 days
(define-constant MAX-CONTENT-SIZE u512)

;; ===================================
;; DATA VARIABLES
;; ===================================

(define-data-var platform-active bool true)
(define-data-var creator-counter uint u0)
(define-data-var content-counter uint u0)
(define-data-var platform-revenue uint u0)

;; ===================================
;; TOKEN DEFINITIONS
;; ===================================

;; Creator reward tokens
(define-fungible-token creator-coins)

;; ===================================
;; DATA MAPS
;; ===================================

;; Creator profiles
(define-map creators
  uint
  {
    creator-address: principal,
    username: (string-ascii 32),
    bio: (string-ascii 256),
    category: (string-ascii 32),
    subscription-price: uint,
    total-subscribers: uint,
    total-content: uint,
    total-earnings: uint,
    reputation-score: uint,
    active: bool,
    created-at: uint
  }
)

;; Published content
(define-map content
  uint
  {
    creator-id: uint,
    title: (string-ascii 64),
    description: (string-ascii 256),
    content-hash: (string-ascii 64),
    content-type: (string-ascii 16),
    premium: bool,
    likes: uint,
    views: uint,
    tips-received: uint,
    published-at: uint
  }
)

;; User subscriptions
(define-map subscriptions
  { subscriber: principal, creator-id: uint }
  {
    active: bool,
    subscribed-at: uint,
    expires-at: uint,
    total-paid: uint
  }
)

;; Content interactions
(define-map content-interactions
  { content-id: uint, user: principal }
  {
    liked: bool,
    viewed: bool,
    tip-amount: uint,
    interaction-date: uint
  }
)

;; Creator analytics
(define-map creator-analytics
  { creator-id: uint, period: uint }
  {
    new-subscribers: uint,
    content-published: uint,
    total-views: uint,
    total-tips: uint,
    revenue-earned: uint
  }
)

;; User activity
(define-map user-activity
  principal
  {
    subscriptions-count: uint,
    content-liked: uint,
    tips-given: uint,
    total-spent: uint,
    last-activity: uint
  }
)

;; ===================================
;; PRIVATE HELPER FUNCTIONS
;; ===================================

(define-private (is-contract-owner (user principal))
  (is-eq user CONTRACT-OWNER)
)

(define-private (calculate-platform-fee (amount uint))
  (/ (* amount PLATFORM-FEE) u10000)
)

(define-private (is-creator-owner (creator-id uint) (user principal))
  (match (map-get? creators creator-id)
    creator-data
    (is-eq user (get creator-address creator-data))
    false
  )
)

(define-private (is-subscribed (user principal) (creator-id uint))
  (match (map-get? subscriptions { subscriber: user, creator-id: creator-id })
    sub-data
    (and (get active sub-data) (> (get expires-at sub-data) burn-block-height))
    false
  )
)

(define-private (can-access-content (content-id uint) (user principal))
  (match (map-get? content content-id)
    content-data
    (if (get premium content-data)
      (is-subscribed user (get creator-id content-data))
      true
    )
    false
  )
)

;; ===================================
;; READ-ONLY FUNCTIONS
;; ===================================

(define-read-only (get-platform-info)
  {
    active: (var-get platform-active),
    total-creators: (var-get creator-counter),
    total-content: (var-get content-counter),
    platform-revenue: (var-get platform-revenue)
  }
)

(define-read-only (get-creator (creator-id uint))
  (map-get? creators creator-id)
)

(define-read-only (get-content (content-id uint))
  (map-get? content content-id)
)

(define-read-only (get-subscription (subscriber principal) (creator-id uint))
  (map-get? subscriptions { subscriber: subscriber, creator-id: creator-id })
)

(define-read-only (get-content-interaction (content-id uint) (user principal))
  (map-get? content-interactions { content-id: content-id, user: user })
)

(define-read-only (get-creator-analytics (creator-id uint) (period uint))
  (map-get? creator-analytics { creator-id: creator-id, period: period })
)

(define-read-only (get-user-activity (user principal))
  (map-get? user-activity user)
)

;; ===================================
;; ADMIN FUNCTIONS
;; ===================================

(define-public (toggle-platform (active bool))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (var-set platform-active active)
    (print { action: "platform-toggled", active: active })
    (ok true)
  )
)

(define-public (withdraw-platform-revenue (amount uint))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (<= amount (var-get platform-revenue)) ERR-INSUFFICIENT-PAYMENT)
    
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    (var-set platform-revenue (- (var-get platform-revenue) amount))
    
    (print { action: "revenue-withdrawn", amount: amount })
    (ok true)
  )
)

(define-public (mint-creator-coins (amount uint) (recipient principal))
  (begin
    (asserts! (is-contract-owner tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INSUFFICIENT-PAYMENT)
    
    (try! (ft-mint? creator-coins amount recipient))
    (print { action: "creator-coins-minted", amount: amount, recipient: recipient })
    (ok true)
  )
)

;; ===================================
;; CREATOR FUNCTIONS
;; ===================================

(define-public (create-creator-profile
  (username (string-ascii 32))
  (bio (string-ascii 256))
  (category (string-ascii 32))
  (subscription-price uint)
)
  (let (
    (creator-id (+ (var-get creator-counter) u1))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (>= subscription-price MIN-SUBSCRIPTION-PRICE) ERR-INSUFFICIENT-PAYMENT)
    
    ;; Create creator profile
    (map-set creators creator-id {
      creator-address: tx-sender,
      username: username,
      bio: bio,
      category: category,
      subscription-price: subscription-price,
      total-subscribers: u0,
      total-content: u0,
      total-earnings: u0,
      reputation-score: u100,
      active: true,
      created-at: burn-block-height
    })
    
    (var-set creator-counter creator-id)
    (print { action: "creator-profile-created", creator-id: creator-id, username: username, price: subscription-price })
    (ok creator-id)
  )
)

(define-public (update-subscription-price (creator-id uint) (new-price uint))
  (let (
    (creator-data (unwrap! (map-get? creators creator-id) ERR-CREATOR-NOT-FOUND))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (is-creator-owner creator-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= new-price MIN-SUBSCRIPTION-PRICE) ERR-INSUFFICIENT-PAYMENT)
    
    (map-set creators creator-id (merge creator-data { subscription-price: new-price }))
    (print { action: "subscription-price-updated", creator-id: creator-id, new-price: new-price })
    (ok true)
  )
)

(define-public (publish-content
  (creator-id uint)
  (title (string-ascii 64))
  (description (string-ascii 256))
  (content-hash (string-ascii 64))
  (content-type (string-ascii 16))
  (premium bool)
)
  (let (
    (content-id (+ (var-get content-counter) u1))
    (creator-data (unwrap! (map-get? creators creator-id) ERR-CREATOR-NOT-FOUND))
    (current-period (/ burn-block-height u1440))
    (analytics-data (default-to { new-subscribers: u0, content-published: u0, total-views: u0, total-tips: u0, revenue-earned: u0 }
                                (map-get? creator-analytics { creator-id: creator-id, period: current-period })))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (is-creator-owner creator-id tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get active creator-data) ERR-CREATOR-NOT-FOUND)
    
    ;; Create content
    (map-set content content-id {
      creator-id: creator-id,
      title: title,
      description: description,
      content-hash: content-hash,
      content-type: content-type,
      premium: premium,
      likes: u0,
      views: u0,
      tips-received: u0,
      published-at: burn-block-height
    })
    
    ;; Update creator stats
    (map-set creators creator-id (merge creator-data {
      total-content: (+ (get total-content creator-data) u1)
    }))
    
    ;; Update analytics
    (map-set creator-analytics { creator-id: creator-id, period: current-period } (merge analytics-data {
      content-published: (+ (get content-published analytics-data) u1)
    }))
    
    ;; Reward creator with coins
    (try! (ft-mint? creator-coins u50 tx-sender))
    
    (var-set content-counter content-id)
    (print { action: "content-published", content-id: content-id, creator-id: creator-id, title: title, premium: premium })
    (ok content-id)
  )
)

;; ===================================
;; SUBSCRIPTION FUNCTIONS
;; ===================================

(define-public (subscribe-to-creator (creator-id uint))
  (let (
    (creator-data (unwrap! (map-get? creators creator-id) ERR-CREATOR-NOT-FOUND))
    (subscription-price (get subscription-price creator-data))
    (platform-fee (calculate-platform-fee subscription-price))
    (creator-payment (- subscription-price platform-fee))
    (expires-at (+ burn-block-height SUBSCRIPTION-DURATION))
    (user-stats (default-to { subscriptions-count: u0, content-liked: u0, tips-given: u0, total-spent: u0, last-activity: u0 }
                            (map-get? user-activity tx-sender)))
    (current-period (/ burn-block-height u1440))
    (analytics-data (default-to { new-subscribers: u0, content-published: u0, total-views: u0, total-tips: u0, revenue-earned: u0 }
                                (map-get? creator-analytics { creator-id: creator-id, period: current-period })))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (get active creator-data) ERR-CREATOR-NOT-FOUND)
    (asserts! (not (is-subscribed tx-sender creator-id)) ERR-ALREADY-SUBSCRIBED)
    
    ;; Transfer payment
    (try! (stx-transfer? subscription-price tx-sender (as-contract tx-sender)))
    
    ;; Pay creator
    (try! (as-contract (stx-transfer? creator-payment tx-sender (get creator-address creator-data))))
    
    ;; Create/update subscription
    (map-set subscriptions { subscriber: tx-sender, creator-id: creator-id } {
      active: true,
      subscribed-at: burn-block-height,
      expires-at: expires-at,
      total-paid: subscription-price
    })
    
    ;; Update creator stats
    (map-set creators creator-id (merge creator-data {
      total-subscribers: (+ (get total-subscribers creator-data) u1),
      total-earnings: (+ (get total-earnings creator-data) creator-payment)
    }))
    
    ;; Update user stats
    (map-set user-activity tx-sender (merge user-stats {
      subscriptions-count: (+ (get subscriptions-count user-stats) u1),
      total-spent: (+ (get total-spent user-stats) subscription-price),
      last-activity: burn-block-height
    }))
    
    ;; Update analytics
    (map-set creator-analytics { creator-id: creator-id, period: current-period } (merge analytics-data {
      new-subscribers: (+ (get new-subscribers analytics-data) u1),
      revenue-earned: (+ (get revenue-earned analytics-data) creator-payment)
    }))
    
    ;; Update platform revenue
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    
    (print { action: "subscribed-to-creator", subscriber: tx-sender, creator-id: creator-id, expires-at: expires-at })
    (ok true)
  )
)

(define-public (renew-subscription (creator-id uint))
  (let (
    (creator-data (unwrap! (map-get? creators creator-id) ERR-CREATOR-NOT-FOUND))
    (sub-data (unwrap! (map-get? subscriptions { subscriber: tx-sender, creator-id: creator-id }) ERR-CREATOR-NOT-FOUND))
    (subscription-price (get subscription-price creator-data))
    (platform-fee (calculate-platform-fee subscription-price))
    (creator-payment (- subscription-price platform-fee))
    (new-expires-at (+ burn-block-height SUBSCRIPTION-DURATION))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (get active creator-data) ERR-CREATOR-NOT-FOUND)
    
    ;; Transfer payment
    (try! (stx-transfer? subscription-price tx-sender (as-contract tx-sender)))
    
    ;; Pay creator
    (try! (as-contract (stx-transfer? creator-payment tx-sender (get creator-address creator-data))))
    
    ;; Update subscription
    (map-set subscriptions { subscriber: tx-sender, creator-id: creator-id } (merge sub-data {
      expires-at: new-expires-at,
      total-paid: (+ (get total-paid sub-data) subscription-price)
    }))
    
    ;; Update creator earnings
    (map-set creators creator-id (merge creator-data {
      total-earnings: (+ (get total-earnings creator-data) creator-payment)
    }))
    
    ;; Update platform revenue
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    
    (print { action: "subscription-renewed", subscriber: tx-sender, creator-id: creator-id, new-expires-at: new-expires-at })
    (ok true)
  )
)

;; ===================================
;; CONTENT INTERACTION FUNCTIONS
;; ===================================

(define-public (like-content (content-id uint))
  (let (
    (content-data (unwrap! (map-get? content content-id) ERR-CONTENT-NOT-FOUND))
    (existing-interaction (map-get? content-interactions { content-id: content-id, user: tx-sender }))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (can-access-content content-id tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Update content likes
    (map-set content content-id (merge content-data {
      likes: (+ (get likes content-data) u1)
    }))
    
    ;; Record user interaction
    (match existing-interaction
      interaction-data
      (map-set content-interactions { content-id: content-id, user: tx-sender } (merge interaction-data {
        liked: true,
        interaction-date: burn-block-height
      }))
      (map-set content-interactions { content-id: content-id, user: tx-sender } {
        liked: true,
        viewed: true,
        tip-amount: u0,
        interaction-date: burn-block-height
      })
    )
    
    ;; Reward creator with coins
    (try! (ft-mint? creator-coins u10 (get creator-address (unwrap! (map-get? creators (get creator-id content-data)) ERR-CREATOR-NOT-FOUND))))
    
    (print { action: "content-liked", content-id: content-id, user: tx-sender })
    (ok true)
  )
)

(define-public (tip-creator (content-id uint) (tip-amount uint))
  (let (
    (content-data (unwrap! (map-get? content content-id) ERR-CONTENT-NOT-FOUND))
    (creator-data (unwrap! (map-get? creators (get creator-id content-data)) ERR-CREATOR-NOT-FOUND))
    (platform-fee (calculate-platform-fee tip-amount))
    (creator-tip (- tip-amount platform-fee))
    (existing-interaction (map-get? content-interactions { content-id: content-id, user: tx-sender }))
    (user-stats (default-to { subscriptions-count: u0, content-liked: u0, tips-given: u0, total-spent: u0, last-activity: u0 }
                            (map-get? user-activity tx-sender)))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (> tip-amount u0) ERR-INSUFFICIENT-PAYMENT)
    
    ;; Transfer tip
    (try! (stx-transfer? tip-amount tx-sender (as-contract tx-sender)))
    
    ;; Pay creator
    (try! (as-contract (stx-transfer? creator-tip tx-sender (get creator-address creator-data))))
    
    ;; Update content tips
    (map-set content content-id (merge content-data {
      tips-received: (+ (get tips-received content-data) tip-amount)
    }))
    
    ;; Update creator earnings
    (map-set creators (get creator-id content-data) (merge creator-data {
      total-earnings: (+ (get total-earnings creator-data) creator-tip)
    }))
    
    ;; Record user interaction
    (match existing-interaction
      interaction-data
      (map-set content-interactions { content-id: content-id, user: tx-sender } (merge interaction-data {
        tip-amount: (+ (get tip-amount interaction-data) tip-amount),
        interaction-date: burn-block-height
      }))
      (map-set content-interactions { content-id: content-id, user: tx-sender } {
        liked: false,
        viewed: true,
        tip-amount: tip-amount,
        interaction-date: burn-block-height
      })
    )
    
    ;; Update user stats
    (map-set user-activity tx-sender (merge user-stats {
      tips-given: (+ (get tips-given user-stats) u1),
      total-spent: (+ (get total-spent user-stats) tip-amount),
      last-activity: burn-block-height
    }))
    
    ;; Update platform revenue
    (var-set platform-revenue (+ (var-get platform-revenue) platform-fee))
    
    ;; Reward both creator and tipper with coins
    (try! (ft-mint? creator-coins u25 (get creator-address creator-data)))
    (try! (ft-mint? creator-coins u5 tx-sender))
    
    (print { action: "creator-tipped", content-id: content-id, tipper: tx-sender, amount: tip-amount })
    (ok true)
  )
)

(define-public (view-content (content-id uint))
  (let (
    (content-data (unwrap! (map-get? content content-id) ERR-CONTENT-NOT-FOUND))
    (existing-interaction (map-get? content-interactions { content-id: content-id, user: tx-sender }))
  )
    (asserts! (var-get platform-active) ERR-NOT-AUTHORIZED)
    (asserts! (can-access-content content-id tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Update content views
    (map-set content content-id (merge content-data {
      views: (+ (get views content-data) u1)
    }))
    
    ;; Record user interaction
    (match existing-interaction
      interaction-data
      (map-set content-interactions { content-id: content-id, user: tx-sender } (merge interaction-data {
        viewed: true,
        interaction-date: burn-block-height
      }))
      (map-set content-interactions { content-id: content-id, user: tx-sender } {
        liked: false,
        viewed: true,
        tip-amount: u0,
        interaction-date: burn-block-height
      })
    )
    
    (print { action: "content-viewed", content-id: content-id, user: tx-sender })
    (ok true)
  )
)

;; ===================================
;; INITIALIZATION
;; ===================================

(begin
  (print "CreatorSpace Platform Initialized")
  (print "Create. Share. Earn.")
)

