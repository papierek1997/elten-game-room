# frozen_string_literal: true
module GameRoomPowerEmpires
  # One bounded reverse search per destination, shared by the whole army.
  # Integer lengths keep diagonal choices deterministic on every runtime.
  module RouteTree
    module_function
    def weighted(size,target,width,incoming,&allowed)
      costs=Array.new(size); hops=Array.new(size)
      costs[target]=0; hops[target]=target
      queue=[[0,target]]
      until queue.empty?
        cost,sector=pop(queue)
        next unless costs[sector]==cost
        incoming[sector].each do |other|
          next unless allowed.call(other)
          diagonal=other%width!=sector%width && other/width!=sector/width
          total=cost+(diagonal ? 1414 : 1000)
          next if costs[other] && costs[other]<=total
          costs[other]=total; hops[other]=sector
          push(queue,[total,other])
        end
      end
      [hops,costs.map { |cost| cost && cost.fdiv(1000) }]
    end

    def push(queue,item)
      index=queue.size
      queue<<item
      while index.positive?
        parent=(index-1)/2
        break if (queue[parent]<=>item)<=0
        queue[index]=queue[parent]; index=parent
      end
      queue[index]=item
    end

    def pop(queue)
      first=queue.first; tail=queue.pop
      return first if queue.empty?
      index=0
      while (child=index*2+1)<queue.size
        child+=1 if child+1<queue.size && (queue[child+1]<=>queue[child])<0
        break if (tail<=>queue[child])<=0
        queue[index]=queue[child]; index=child
      end
      queue[index]=tail
      first
    end
    private_class_method :push,:pop
  end
end
