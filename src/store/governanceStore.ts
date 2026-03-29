import { create } from 'zustand';
import { persist } from 'zustand/middleware';

interface User {
  address: string;
  votingPower: string;
  delegatedPower: string;
  lastVoteTime: number;
  proposalCount: number;
}

interface Proposal {
  id: string;
  title: string;
  description: string;
  proposer: string;
  state: 'Pending' | 'Active' | 'Canceled' | 'Defeated' | 'Succeeded' | 'Queued' | 'Expired' | 'Executed';
  forVotes: string;
  againstVotes: string;
  abstainVotes: string;
  startBlock: string;
  endBlock: string;
  timestamp: number;
  hasVoted: boolean;
  voteSupport?: number;
}

interface Transaction {
  id: string;
  destination: string;
  value: string;
  data: string;
  description: string;
  proposer: string;
  executed: boolean;
  numConfirmations: number;
  createdAt: number;
  executesAt: number;
  isConfirmed: boolean;
}

interface GovernanceStore {
  // User state
  user: User | null;
  isConnected: boolean;
  connecting: boolean;
  
  // Proposals
  proposals: Proposal[];
  loadingProposals: boolean;
  
  // Transactions
  transactions: Transaction[];
  loadingTransactions: boolean;
  
  // UI state
  selectedProposal: Proposal | null;
  showCreateProposal: boolean;
  showMultiSig: boolean;
  
  // Actions
  setUser: (user: User | null) => void;
  setConnected: (connected: boolean) => void;
  setConnecting: (connecting: boolean) => void;
  
  setProposals: (proposals: Proposal[]) => void;
  setLoadingProposals: (loading: boolean) => void;
  addProposal: (proposal: Proposal) => void;
  updateProposal: (id: string, updates: Partial<Proposal>) => void;
  
  setTransactions: (transactions: Transaction[]) => void;
  setLoadingTransactions: (loading: boolean) => void;
  addTransaction: (transaction: Transaction) => void;
  updateTransaction: (id: string, updates: Partial<Transaction>) => void;
  
  setSelectedProposal: (proposal: Proposal | null) => void;
  setShowCreateProposal: (show: boolean) => void;
  setShowMultiSig: (show: boolean) => void;
  
  // Computed
  activeProposals: () => Proposal[];
  executedProposals: () => Proposal[];
  pendingTransactions: () => Transaction[];
  confirmedTransactions: () => Transaction[];
}

export const useGovernanceStore = create<GovernanceStore>()(
  persist(
    (set, get) => ({
      // Initial state
      user: null,
      isConnected: false,
      connecting: false,
      
      proposals: [],
      loadingProposals: false,
      
      transactions: [],
      loadingTransactions: false,
      
      selectedProposal: null,
      showCreateProposal: false,
      showMultiSig: false,
      
      // Actions
      setUser: (user) => set({ user }),
      setConnected: (connected) => set({ isConnected: connected }),
      setConnecting: (connecting) => set({ connecting }),
      
      setProposals: (proposals) => set({ proposals }),
      setLoadingProposals: (loading) => set({ loadingProposals: loading }),
      addProposal: (proposal) => set((state) => ({ 
        proposals: [proposal, ...state.proposals] 
      })),
      updateProposal: (id, updates) => set((state) => ({
        proposals: state.proposals.map(p => 
          p.id === id ? { ...p, ...updates } : p
        )
      })),
      
      setTransactions: (transactions) => set({ transactions }),
      setLoadingTransactions: (loading) => set({ loadingTransactions: loading }),
      addTransaction: (transaction) => set((state) => ({ 
        transactions: [transaction, ...state.transactions] 
      })),
      updateTransaction: (id, updates) => set((state) => ({
        transactions: state.transactions.map(t => 
          t.id === id ? { ...t, ...updates } : t
        )
      })),
      
      setSelectedProposal: (proposal) => set({ selectedProposal: proposal }),
      setShowCreateProposal: (show) => set({ showCreateProposal: show }),
      setShowMultiSig: (show) => set({ showMultiSig: show }),
      
      // Computed
      activeProposals: () => get().proposals.filter(p => p.state === 'Active'),
      executedProposals: () => get().proposals.filter(p => p.state === 'Executed'),
      pendingTransactions: () => get().transactions.filter(t => !t.executed),
      confirmedTransactions: () => get().transactions.filter(t => t.isConfirmed),
    }),
    {
      name: 'governance-store',
      partialize: (state) => ({
        user: state.user,
        proposals: state.proposals,
        transactions: state.transactions,
      }),
    }
  )
);
