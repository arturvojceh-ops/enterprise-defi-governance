import { useState, useEffect } from 'react';
import { useAccount, useContract, useSigner } from 'wagmi';
import { formatEther, formatUnits } from 'viem';
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs';
import { Clock, Users, CheckCircle, XCircle, AlertCircle } from 'lucide-react';
import { GOVERNANCE_ADDRESS, GOVERNANCE_ABI } from '@/constants/contracts';

interface Proposal {
  id: string;
  proposer: string;
  description: string;
  targets: string[];
  values: string[];
  calldatas: string[];
  startBlock: string;
  endBlock: string;
  forVotes: string;
  againstVotes: string;
  abstainVotes: string;
  state: 'Pending' | 'Active' | 'Canceled' | 'Defeated' | 'Succeeded' | 'Queued' | 'Expired' | 'Executed';
  timestamp: string;
}

export const GovernanceDashboard = () => {
  const { address } = useAccount();
  const { data: signer } = useSigner();
  const [proposals, setProposals] = useState<Proposal[]>([]);
  const [loading, setLoading] = useState(true);
  const [voting, setVoting] = useState<string | null>(null);

  const governanceContract = useContract({
    address: GOVERNANCE_ADDRESS,
    abi: GOVERNANCE_ABI,
    signerOrProvider: signer,
  });

  useEffect(() => {
    loadProposals();
  }, [governanceContract, address]);

  const loadProposals = async () => {
    try {
      setLoading(true);
      if (!governanceContract) return;

      // Get proposal count
      const proposalCount = await governanceContract.proposalCount();
      const loadedProposals: Proposal[] = [];

      // Load each proposal
      for (let i = 1; i <= Number(proposalCount); i++) {
        try {
          const proposal = await governanceContract.proposals(i);
          const state = await governanceContract.state(i);
          
          loadedProposals.push({
            id: i.toString(),
            proposer: proposal.proposer,
            description: proposal.description,
            targets: proposal.targets,
            values: proposal.values.map((v: bigint) => formatEther(v)),
            calldatas: proposal.calldatas,
            startBlock: proposal.startBlock.toString(),
            endBlock: proposal.endBlock.toString(),
            forVotes: formatUnits(proposal.forVotes, 18),
            againstVotes: formatUnits(proposal.againstVotes, 18),
            abstainVotes: formatUnits(proposal.abstainVotes, 18),
            state: getProposalStateName(Number(state)),
            timestamp: proposal.timestamp.toString(),
          });
        } catch (error) {
          console.error(`Error loading proposal ${i}:`, error);
        }
      }

      setProposals(loadedProposals.reverse()); // Show newest first
    } catch (error) {
      console.error('Error loading proposals:', error);
    } finally {
      setLoading(false);
    }
  };

  const handleVote = async (proposalId: string, support: number) => {
    if (!governanceContract || !address) return;

    try {
      setVoting(proposalId);
      const tx = await governanceContract.castVote(proposalId, support);
      await tx.wait();
      await loadProposals(); // Reload proposals
    } catch (error) {
      console.error('Error voting:', error);
    } finally {
      setVoting(null);
    }
  };

  const getProposalStateName = (state: number): Proposal['state'] => {
    const states: Proposal['state'][] = [
      'Pending', 'Active', 'Canceled', 'Defeated', 
      'Succeeded', 'Queued', 'Expired', 'Executed'
    ];
    return states[state] || 'Pending';
  };

  const getStateColor = (state: Proposal['state']) => {
    switch (state) {
      case 'Active': return 'bg-blue-100 text-blue-800';
      case 'Succeeded': return 'bg-green-100 text-green-800';
      case 'Executed': return 'bg-purple-100 text-purple-800';
      case 'Defeated': return 'bg-red-100 text-red-800';
      case 'Canceled': return 'bg-gray-100 text-gray-800';
      case 'Expired': return 'bg-orange-100 text-orange-800';
      default: return 'bg-yellow-100 text-yellow-800';
    }
  };

  const getStateIcon = (state: Proposal['state']) => {
    switch (state) {
      case 'Active': return <Clock className="w-4 h-4" />;
      case 'Succeeded': return <CheckCircle className="w-4 h-4" />;
      case 'Executed': return <CheckCircle className="w-4 h-4" />;
      case 'Defeated': return <XCircle className="w-4 h-4" />;
      case 'Canceled': return <XCircle className="w-4 h-4" />;
      case 'Expired': return <AlertCircle className="w-4 h-4" />;
      default: return <AlertCircle className="w-4 h-4" />;
    }
  };

  const activeProposals = proposals.filter(p => p.state === 'Active');
  const executedProposals = proposals.filter(p => p.state === 'Executed');
  const totalVotingPower = proposals.reduce((sum, p) => 
    sum + parseFloat(p.forVotes) + parseFloat(p.againstVotes) + parseFloat(p.abstainVotes), 0
  );

  if (loading) {
    return (
      <div className="flex items-center justify-center min-h-[400px]">
        <div className="animate-spin rounded-full h-12 w-12 border-b-2 border-blue-600"></div>
      </div>
    );
  }

  return (
    <div className="space-y-6">
      {/* Stats Cards */}
      <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-4">
        <Card>
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
            <CardTitle className="text-sm font-medium">Active Proposals</CardTitle>
            <Users className="h-4 w-4 text-muted-foreground" />
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold">{activeProposals.length}</div>
            <p className="text-xs text-muted-foreground">
              Currently voting
            </p>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
            <CardTitle className="text-sm font-medium">Executed Proposals</CardTitle>
            <CheckCircle className="h-4 w-4 text-muted-foreground" />
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold">{executedProposals.length}</div>
            <p className="text-xs text-muted-foreground">
              Successfully implemented
            </p>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
            <CardTitle className="text-sm font-medium">Total Voting Power</CardTitle>
            <Users className="h-4 w-4 text-muted-foreground" />
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold">
              {totalVotingPower.toLocaleString()}
            </div>
            <p className="text-xs text-muted-foreground">
              EGT tokens
            </p>
          </CardContent>
        </Card>

        <Card>
          <CardHeader className="flex flex-row items-center justify-between space-y-0 pb-2">
            <CardTitle className="text-sm font-medium">Participation Rate</CardTitle>
            <Users className="h-4 w-4 text-muted-foreground" />
          </CardHeader>
          <CardContent>
            <div className="text-2xl font-bold">
              {proposals.length > 0 ? 
                Math.round((executedProposals.length / proposals.length) * 100) : 0
              }%
            </div>
            <p className="text-xs text-muted-foreground">
              Success rate
            </p>
          </CardContent>
        </Card>
      </div>

      {/* Proposals */}
      <Tabs defaultValue="active" className="space-y-4">
        <TabsList>
          <TabsTrigger value="active">Active ({activeProposals.length})</TabsTrigger>
          <TabsTrigger value="all">All ({proposals.length})</TabsTrigger>
          <TabsTrigger value="executed">Executed ({executedProposals.length})</TabsTrigger>
        </TabsList>

        <TabsContent value="active" className="space-y-4">
          {activeProposals.length === 0 ? (
            <Card>
              <CardContent className="flex items-center justify-center min-h-[200px]">
                <p className="text-muted-foreground">No active proposals</p>
              </CardContent>
            </Card>
          ) : (
            activeProposals.map((proposal) => (
              <ProposalCard
                key={proposal.id}
                proposal={proposal}
                onVote={handleVote}
                voting={voting}
                canVote={true}
              />
            ))
          )}
        </TabsContent>

        <TabsContent value="all" className="space-y-4">
          {proposals.map((proposal) => (
            <ProposalCard
              key={proposal.id}
              proposal={proposal}
              onVote={handleVote}
              voting={voting}
              canVote={proposal.state === 'Active'}
            />
          ))}
        </TabsContent>

        <TabsContent value="executed" className="space-y-4">
          {executedProposals.length === 0 ? (
            <Card>
              <CardContent className="flex items-center justify-center min-h-[200px]">
                <p className="text-muted-foreground">No executed proposals</p>
              </CardContent>
            </Card>
          ) : (
            executedProposals.map((proposal) => (
              <ProposalCard
                key={proposal.id}
                proposal={proposal}
                onVote={handleVote}
                voting={voting}
                canVote={false}
              />
            ))
          )}
        </TabsContent>
      </Tabs>
    </div>
  );
};

interface ProposalCardProps {
  proposal: Proposal;
  onVote: (id: string, support: number) => void;
  voting: string | null;
  canVote: boolean;
}

const ProposalCard: React.FC<ProposalCardProps> = ({ 
  proposal, 
  onVote, 
  voting, 
  canVote 
}) => {
  const totalVotes = parseFloat(proposal.forVotes) + 
                    parseFloat(proposal.againstVotes) + 
                    parseFloat(proposal.abstainVotes);
  
  const forPercentage = totalVotes > 0 ? (parseFloat(proposal.forVotes) / totalVotes) * 100 : 0;
  const againstPercentage = totalVotes > 0 ? (parseFloat(proposal.againstVotes) / totalVotes) * 100 : 0;
  const abstainPercentage = totalVotes > 0 ? (parseFloat(proposal.abstainVotes) / totalVotes) * 100 : 0;

  const getStateColor = (state: Proposal['state']) => {
    switch (state) {
      case 'Active': return 'bg-blue-100 text-blue-800';
      case 'Succeeded': return 'bg-green-100 text-green-800';
      case 'Executed': return 'bg-purple-100 text-purple-800';
      case 'Defeated': return 'bg-red-100 text-red-800';
      case 'Canceled': return 'bg-gray-100 text-gray-800';
      case 'Expired': return 'bg-orange-100 text-orange-800';
      default: return 'bg-yellow-100 text-yellow-800';
    }
  };

  const getStateIcon = (state: Proposal['state']) => {
    switch (state) {
      case 'Active': return <Clock className="w-4 h-4" />;
      case 'Succeeded': return <CheckCircle className="w-4 h-4" />;
      case 'Executed': return <CheckCircle className="w-4 h-4" />;
      case 'Defeated': return <XCircle className="w-4 h-4" />;
      case 'Canceled': return <XCircle className="w-4 h-4" />;
      case 'Expired': return <AlertCircle className="w-4 h-4" />;
      default: return <AlertCircle className="w-4 h-4" />;
    }
  };

  return (
    <Card>
      <CardHeader>
        <div className="flex items-center justify-between">
          <div className="flex items-center space-x-2">
            <CardTitle className="text-lg">Proposal #{proposal.id}</CardTitle>
            <Badge className={getStateColor(proposal.state)}>
              <div className="flex items-center space-x-1">
                {getStateIcon(proposal.state)}
                <span>{proposal.state}</span>
              </div>
            </Badge>
          </div>
          <div className="text-sm text-muted-foreground">
            Proposed by {proposal.proposer.slice(0, 6)}...{proposal.proposer.slice(-4)}
          </div>
        </div>
        <CardDescription>{proposal.description}</CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        {/* Voting Results */}
        <div className="space-y-2">
          <div className="flex justify-between text-sm">
            <span>For: {parseFloat(proposal.forVotes).toLocaleString()} EGT</span>
            <span>{forPercentage.toFixed(1)}%</span>
          </div>
          <div className="w-full bg-gray-200 rounded-full h-2">
            <div 
              className="bg-green-600 h-2 rounded-full" 
              style={{ width: `${forPercentage}%` }}
            ></div>
          </div>

          <div className="flex justify-between text-sm">
            <span>Against: {parseFloat(proposal.againstVotes).toLocaleString()} EGT</span>
            <span>{againstPercentage.toFixed(1)}%</span>
          </div>
          <div className="w-full bg-gray-200 rounded-full h-2">
            <div 
              className="bg-red-600 h-2 rounded-full" 
              style={{ width: `${againstPercentage}%` }}
            ></div>
          </div>

          <div className="flex justify-between text-sm">
            <span>Abstain: {parseFloat(proposal.abstainVotes).toLocaleString()} EGT</span>
            <span>{abstainPercentage.toFixed(1)}%</span>
          </div>
          <div className="w-full bg-gray-200 rounded-full h-2">
            <div 
              className="bg-yellow-600 h-2 rounded-full" 
              style={{ width: `${abstainPercentage}%` }}
            ></div>
          </div>
        </div>

        {/* Voting Buttons */}
        {canVote && (
          <div className="flex space-x-2">
            <Button
              onClick={() => onVote(proposal.id, 1)} // For
              disabled={voting === proposal.id}
              className="flex-1"
              variant="default"
            >
              {voting === proposal.id ? 'Voting...' : 'Vote For'}
            </Button>
            <Button
              onClick={() => onVote(proposal.id, 0)} // Against
              disabled={voting === proposal.id}
              className="flex-1"
              variant="destructive"
            >
              {voting === proposal.id ? 'Voting...' : 'Vote Against'}
            </Button>
            <Button
              onClick={() => onVote(proposal.id, 2)} // Abstain
              disabled={voting === proposal.id}
              className="flex-1"
              variant="outline"
            >
              {voting === proposal.id ? 'Voting...' : 'Abstain'}
            </Button>
          </div>
        )}

        {/* Proposal Details */}
        <div className="text-sm text-muted-foreground">
          <div>Start Block: {proposal.startBlock}</div>
          <div>End Block: {proposal.endBlock}</div>
          <div>Targets: {proposal.targets.length}</div>
          <div>Total Value: {proposal.values.reduce((sum, val) => sum + parseFloat(val), 0).toFixed(4)} ETH</div>
        </div>
      </CardContent>
    </Card>
  );
};
