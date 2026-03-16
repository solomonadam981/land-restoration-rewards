;; Land Restoration Rewards Contract
;; A tokenized incentive system for rewarding communities that restore degraded land

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-already-verified (err u105))
(define-constant err-not-verifier (err u106))
(define-constant err-project-inactive (err u107))
(define-constant err-insufficient-progress (err u108))
(define-constant err-already-claimed (err u109))
(define-constant err-invalid-status (err u110))
(define-constant err-minimum-not-met (err u111))

;; Token reward rates per unit
(define-constant tokens-per-hectare u1000)
(define-constant tokens-per-tree u10)
(define-constant milestone-bonus u5000)
(define-constant early-adopter-multiplier u150)
(define-constant completion-bonus u10000)

;; Data Variables
(define-data-var project-counter uint u0)
(define-data-var community-counter uint u0)
(define-data-var total-tokens-distributed uint u0)
(define-data-var total-hectares-restored uint u0)
(define-data-var total-trees-planted uint u0)
(define-data-var verification-threshold uint u2)
(define-data-var minimum-project-size uint u10)
(define-data-var platform-active bool true)

;; Data Maps

;; Community profiles
(define-map communities
  { community-id: uint }
  {
    name: (string-ascii 100),
    lead-address: principal,
    total-projects: uint,
    total-rewards: uint,
    reputation-score: uint,
    join-date: uint,
    active: bool
  }
)

;; Community address lookup
(define-map community-by-address
  { address: principal }
  { community-id: uint }
)

;; Restoration projects
(define-map projects
  { project-id: uint }
  {
    community-id: uint,
    creator: principal,
    target-hectares: uint,
    target-trees: uint,
    actual-hectares: uint,
    actual-trees: uint,
    description: (string-ascii 200),
    start-block: uint,
    completion-block: uint,
    status: (string-ascii 20),
    verification-count: uint,
    rewards-claimed: bool,
    total-reward: uint
  }
)

;; Verification records
(define-map verifications
  { project-id: uint, verifier: principal }
  {
    hectares-verified: uint,
    trees-verified: uint,
    verification-block: uint,
    evidence-hash: (string-ascii 64),
    approved: bool
  }
)

;; Authorized verifiers
(define-map verifiers
  { verifier: principal }
  {
    authorized: bool,
    verifications-completed: uint,
    reputation: uint
  }
)

;; Milestone tracking
(define-map milestones
  { project-id: uint, milestone-number: uint }
  {
    target-percentage: uint,
    achieved: bool,
    achievement-block: uint,
    reward-amount: uint
  }
)

;; Reward claims
(define-map reward-claims
  { project-id: uint, claimer: principal }
  {
    amount: uint,
    claim-block: uint
  }
)

;; Token balances
(define-map token-balances
  { holder: principal }
  { balance: uint }
)

;; Read-only functions

(define-read-only (get-project (project-id uint))
  (map-get? projects { project-id: project-id })
)

(define-read-only (get-community (community-id uint))
  (map-get? communities { community-id: community-id })
)

(define-read-only (get-community-by-address (address principal))
  (map-get? community-by-address { address: address })
)

(define-read-only (get-verification (project-id uint) (verifier principal))
  (map-get? verifications { project-id: project-id, verifier: verifier })
)

(define-read-only (is-verifier (address principal))
  (default-to false (get authorized (map-get? verifiers { verifier: address })))
)

(define-read-only (get-token-balance (holder principal))
  (default-to u0 (get balance (map-get? token-balances { holder: holder })))
)

(define-read-only (get-milestone (project-id uint) (milestone-number uint))
  (map-get? milestones { project-id: project-id, milestone-number: milestone-number })
)

(define-read-only (get-platform-stats)
  (ok {
    total-projects: (var-get project-counter),
    total-communities: (var-get community-counter),
    total-tokens-distributed: (var-get total-tokens-distributed),
    total-hectares-restored: (var-get total-hectares-restored),
    total-trees-planted: (var-get total-trees-planted),
    platform-active: (var-get platform-active)
  })
)

(define-read-only (calculate-project-reward (project-id uint))
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
      (hectare-reward (* (get actual-hectares project-data) tokens-per-hectare))
      (tree-reward (* (get actual-trees project-data) tokens-per-tree))
      (base-reward (+ hectare-reward tree-reward))
      (completion-percentage (/ (* (get actual-hectares project-data) u100) (get target-hectares project-data)))
    )
    (ok {
      base-reward: base-reward,
      completion-percentage: completion-percentage,
      eligible-for-bonus: (>= completion-percentage u100)
    })
  )
)

;; Private functions

(define-private (mint-tokens (recipient principal) (amount uint))
  (let
    (
      (current-balance (get-token-balance recipient))
      (new-balance (+ current-balance amount))
    )
    (map-set token-balances
      { holder: recipient }
      { balance: new-balance }
    )
    (var-set total-tokens-distributed (+ (var-get total-tokens-distributed) amount))
    true
  )
)

(define-private (update-community-stats (community-id uint) (reward-amount uint))
  (let
    (
      (community-data (unwrap! (get-community community-id) err-not-found))
      (new-total-rewards (+ (get total-rewards community-data) reward-amount))
      (new-reputation (+ (get reputation-score community-data) u10))
    )
    (map-set communities
      { community-id: community-id }
      (merge community-data {
        total-rewards: new-total-rewards,
        reputation-score: new-reputation
      })
    )
    (ok true)
  )
)

;; Public functions

;; Community management
(define-public (register-community (name (string-ascii 100)))
  (let
    (
      (new-id (+ (var-get community-counter) u1))
      (caller tx-sender)
    )
    (asserts! (var-get platform-active) err-invalid-status)
    (asserts! (is-none (get-community-by-address caller)) err-already-exists)
    
    (map-set communities
      { community-id: new-id }
      {
        name: name,
        lead-address: caller,
        total-projects: u0,
        total-rewards: u0,
        reputation-score: u100,
        join-date: stacks-block-height,
        active: true
      }
    )
    
    (map-set community-by-address
      { address: caller }
      { community-id: new-id }
    )
    
    (var-set community-counter new-id)
    (ok new-id)
  )
)

;; Project management
(define-public (register-project (target-hectares uint) (description (string-ascii 200)) (target-trees uint))
  (let
    (
      (new-id (+ (var-get project-counter) u1))
      (caller tx-sender)
      (community-lookup (unwrap! (get-community-by-address caller) err-not-found))
      (community-id (get community-id community-lookup))
      (community-data (unwrap! (get-community community-id) err-not-found))
    )
    (asserts! (var-get platform-active) err-invalid-status)
    (asserts! (>= target-hectares (var-get minimum-project-size)) err-minimum-not-met)
    (asserts! (> target-trees u0) err-invalid-amount)
    
    (map-set projects
      { project-id: new-id }
      {
        community-id: community-id,
        creator: caller,
        target-hectares: target-hectares,
        target-trees: target-trees,
        actual-hectares: u0,
        actual-trees: u0,
        description: description,
        start-block: stacks-block-height,
        completion-block: u0,
        status: "active",
        verification-count: u0,
        rewards-claimed: false,
        total-reward: u0
      }
    )
    
    ;; Create milestones
    (map-set milestones
      { project-id: new-id, milestone-number: u1 }
      { target-percentage: u25, achieved: false, achievement-block: u0, reward-amount: u0 }
    )
    (map-set milestones
      { project-id: new-id, milestone-number: u2 }
      { target-percentage: u50, achieved: false, achievement-block: u0, reward-amount: u0 }
    )
    (map-set milestones
      { project-id: new-id, milestone-number: u3 }
      { target-percentage: u75, achieved: false, achievement-block: u0, reward-amount: u0 }
    )
    (map-set milestones
      { project-id: new-id, milestone-number: u4 }
      { target-percentage: u100, achieved: false, achievement-block: u0, reward-amount: u0 }
    )
    
    ;; Update community stats
    (map-set communities
      { community-id: community-id }
      (merge community-data {
        total-projects: (+ (get total-projects community-data) u1)
      })
    )
    
    (var-set project-counter new-id)
    (ok new-id)
  )
)

;; Verification system
(define-public (authorize-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set verifiers
      { verifier: verifier }
      {
        authorized: true,
        verifications-completed: u0,
        reputation: u100
      }
    )
    (ok true)
  )
)

(define-public (submit-verification (project-id uint) (hectares-verified uint) (trees-verified uint) (evidence-hash (string-ascii 64)))
  (let
    (
      (caller tx-sender)
      (project-data (unwrap! (get-project project-id) err-not-found))
      (verifier-data (unwrap! (map-get? verifiers { verifier: caller }) err-not-verifier))
    )
    (asserts! (get authorized verifier-data) err-not-verifier)
    (asserts! (is-eq (get status project-data) "active") err-project-inactive)
    (asserts! (is-none (get-verification project-id caller)) err-already-verified)
    
    (map-set verifications
      { project-id: project-id, verifier: caller }
      {
        hectares-verified: hectares-verified,
        trees-verified: trees-verified,
        verification-block: stacks-block-height,
        evidence-hash: evidence-hash,
        approved: true
      }
    )
    
    ;; Update project verification count
    (map-set projects
      { project-id: project-id }
      (merge project-data {
        verification-count: (+ (get verification-count project-data) u1)
      })
    )
    
    ;; Update verifier stats
    (map-set verifiers
      { verifier: caller }
      (merge verifier-data {
        verifications-completed: (+ (get verifications-completed verifier-data) u1),
        reputation: (+ (get reputation verifier-data) u5)
      })
    )
    
    (ok true)
  )
)

(define-public (update-project-progress (project-id uint) (hectares-completed uint) (trees-planted uint))
  (let
    (
      (caller tx-sender)
      (project-data (unwrap! (get-project project-id) err-not-found))
    )
    (asserts! (is-eq caller (get creator project-data)) err-unauthorized)
    (asserts! (is-eq (get status project-data) "active") err-project-inactive)
    (asserts! (>= (get verification-count project-data) (var-get verification-threshold)) err-insufficient-progress)
    
    (map-set projects
      { project-id: project-id }
      (merge project-data {
        actual-hectares: hectares-completed,
        actual-trees: trees-planted
      })
    )
    
    ;; Update global stats
    (var-set total-hectares-restored (+ (var-get total-hectares-restored) hectares-completed))
    (var-set total-trees-planted (+ (var-get total-trees-planted) trees-planted))
    
    ;; Check and update milestones
    (try! (check-milestone project-id u1))
    (try! (check-milestone project-id u2))
    (try! (check-milestone project-id u3))
    (try! (check-milestone project-id u4))
    
    (ok true)
  )
)

(define-private (check-milestone (project-id uint) (milestone-number uint))
  (let
    (
      (project-data (unwrap! (get-project project-id) err-not-found))
      (milestone-data (unwrap! (get-milestone project-id milestone-number) err-not-found))
      (completion-percentage (/ (* (get actual-hectares project-data) u100) (get target-hectares project-data)))
    )
    (if (and 
          (>= completion-percentage (get target-percentage milestone-data))
          (not (get achieved milestone-data)))
      (begin
        (map-set milestones
          { project-id: project-id, milestone-number: milestone-number }
          (merge milestone-data {
            achieved: true,
            achievement-block: stacks-block-height,
            reward-amount: milestone-bonus
          })
        )
        (ok true)
      )
      (ok false)
    )
  )
)

(define-public (mark-project-complete (project-id uint))
  (let
    (
      (caller tx-sender)
      (project-data (unwrap! (get-project project-id) err-not-found))
      (completion-percentage (/ (* (get actual-hectares project-data) u100) (get target-hectares project-data)))
    )
    (asserts! (is-eq caller (get creator project-data)) err-unauthorized)
    (asserts! (is-eq (get status project-data) "active") err-project-inactive)
    (asserts! (>= completion-percentage u100) err-insufficient-progress)
    (asserts! (>= (get verification-count project-data) (var-get verification-threshold)) err-insufficient-progress)
    
    (map-set projects
      { project-id: project-id }
      (merge project-data {
        status: "completed",
        completion-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Reward distribution
(define-public (claim-rewards (project-id uint))
  (let
    (
      (caller tx-sender)
      (project-data (unwrap! (get-project project-id) err-not-found))
      (community-id (get community-id project-data))
      (hectare-reward (* (get actual-hectares project-data) tokens-per-hectare))
      (tree-reward (* (get actual-trees project-data) tokens-per-tree))
      (base-reward (+ hectare-reward tree-reward))
      (milestone-rewards (+ 
        (if (get achieved (unwrap! (get-milestone project-id u1) err-not-found)) milestone-bonus u0)
        (+ (if (get achieved (unwrap! (get-milestone project-id u2) err-not-found)) milestone-bonus u0)
          (+ (if (get achieved (unwrap! (get-milestone project-id u3) err-not-found)) milestone-bonus u0)
            (if (get achieved (unwrap! (get-milestone project-id u4) err-not-found)) milestone-bonus u0)))))
      (completion-bonus-amount (if (is-eq (get status project-data) "completed") completion-bonus u0))
      (total-reward (+ (+ base-reward milestone-rewards) completion-bonus-amount))
    )
    (asserts! (is-eq caller (get creator project-data)) err-unauthorized)
    (asserts! (not (get rewards-claimed project-data)) err-already-claimed)
    (asserts! (> total-reward u0) err-invalid-amount)
    
    ;; Mint tokens to creator
    (mint-tokens caller total-reward)
    
    ;; Record claim
    (map-set reward-claims
      { project-id: project-id, claimer: caller }
      {
        amount: total-reward,
        claim-block: stacks-block-height
      }
    )
    
    ;; Update project
    (map-set projects
      { project-id: project-id }
      (merge project-data {
        rewards-claimed: true,
        total-reward: total-reward
      })
    )
    
    ;; Update community stats
    (try! (update-community-stats community-id total-reward))
    
    (ok total-reward)
  )
)

;; Admin functions
(define-public (set-verification-threshold (new-threshold uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set verification-threshold new-threshold)
    (ok true)
  )
)

(define-public (set-minimum-project-size (new-minimum uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set minimum-project-size new-minimum)
    (ok true)
  )
)

(define-public (toggle-platform-status)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set platform-active (not (var-get platform-active)))
    (ok (var-get platform-active))
  )
)

(define-public (revoke-verifier (verifier principal))
  (let
    (
      (verifier-data (unwrap! (map-get? verifiers { verifier: verifier }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set verifiers
      { verifier: verifier }
      (merge verifier-data { authorized: false })
    )
    (ok true)
  )
)

;; title: land-restoration-rewards
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

