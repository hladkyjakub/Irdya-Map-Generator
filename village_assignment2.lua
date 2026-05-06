local function create_priority_queue() --used to sort quicker than lua sorting can
    local heap = {}
	local size = 0

    -- Internal helper: swap elements
    local function swap(i, j)
        heap[i], heap[j] = heap[j], heap[i]
    end

    -- Insert a tile with cost
    local function insert(tile, cost)
        size = size + 1
		heap[size] = {tile = tile, cost = cost}
		local i = size
        while i > 1 do
            local parent = i >> 1
            if heap[parent].cost <= heap[i].cost then break end
            swap(i, parent)
            i = parent
        end
    end

    -- Pop the lowest-cost tile
    local function pop()
        if size == 0 then return nil end

        local top = heap[1]
        heap[1] = heap[size]
        heap[size] = nil
		size = size - 1

        local i = 1
        while true do
            local left = i << 1
            local right = left + 1
            local smallest = i

            if left <= size and heap[left].cost < heap[smallest].cost then
                smallest = left
            end
            if right <= size and heap[right].cost < heap[smallest].cost then
                smallest = right
            end

            if smallest == i then break end
            swap(i, smallest)
            i = smallest
        end

        return top.tile, top.cost
    end

    return {
        insert = insert,
        pop = pop,
        empty = function() return size == 0 end,
		size = function() return size end
    }
end

-- Village types (workers)
local VILLAGES = {
    "adobe", "tent", "orcish", "elven", "cottage", "human", "windmill",
    "stone", "tropical", "drake", "cave", "dwarven", "hut", "cabin",
    "igloo", "swamp", "merfolk"
}

-- Edge structure for the flow network
local function create_edge(to, capacity, cost, flow, reverse_idx)
    return {
        to = to,
        capacity = capacity,
        cost = cost,
        flow = flow or 0,
        reverse_idx = reverse_idx
    }
end

-- Graph structure for minimum cost flow
local function create_graph(num_nodes)
    local graph = {
        nodes = num_nodes,
        edges = {},
        node_potential = {}
    }

    for i = 1, num_nodes do
        graph.edges[i] = {}
        graph.node_potential[i] = 0
    end

    return graph
end

-- Add edge to the flow network
local function add_edge(graph, from, to, capacity, cost)
    local forward_idx = #graph.edges[from] + 1
    local reverse_idx = #graph.edges[to] + 1

    local forward_edge = create_edge(to, capacity, cost, 0, reverse_idx)
    local reverse_edge = create_edge(from, 0, -cost, 0, forward_idx)

    table.insert(graph.edges[from], forward_edge)
    table.insert(graph.edges[to], reverse_edge)
end


-- Shortest path with potentials (for min-cost flow)
local function shortest_path_with_potentials(graph, source, sink)
    local dist = {}
    local parent = {}
    local parent_edge_idx = {}

    for i = 1, graph.nodes do
        dist[i] = math.huge
        parent[i] = -1
        parent_edge_idx[i] = -1
    end

    dist[source] = 0
    local pq = create_priority_queue()
    pq.insert(source, 0)

    while not pq.empty() do
        local u,d = pq.pop()

        if d > dist[u] then
            goto continue
        end

        for edge_idx, edge in ipairs(graph.edges[u]) do
            if edge.capacity > edge.flow then
                local v = edge.to
                local weight = edge.cost + graph.node_potential[u] - graph.node_potential[v]

                if dist[u] + weight < dist[v] then
                    dist[v] = dist[u] + weight
                    parent[v] = u
                    parent_edge_idx[v] = edge_idx
                    pq.insert(v, dist[v])
                end
            end
        end

        ::continue::
    end

    return dist, parent, parent_edge_idx
end

-- Minimum Cost Maximum Flow algorithm
local function min_cost_max_flow(graph, source, sink, max_flow_needed)
    local total_cost = 0
    local total_flow = 0

    while total_flow < max_flow_needed do
        local dist, parent, parent_edge_idx = shortest_path_with_potentials(graph, source, sink)

        if dist[sink] == math.huge then
            break -- No more augmenting paths
        end

        -- Update potentials
        for i = 1, graph.nodes do
            if dist[i] < math.huge then
                graph.node_potential[i] = graph.node_potential[i] + dist[i]
            end
        end

        -- Find bottleneck capacity along the path
        local flow = max_flow_needed - total_flow
        local current = sink

        while current ~= source do
            local prev = parent[current]
            local edge_idx = parent_edge_idx[current]
            local edge = graph.edges[prev][edge_idx]
            flow = math.min(flow, edge.capacity - edge.flow)
            current = prev
        end

        -- Update flow along the path
        current = sink
        while current ~= source do
            local prev = parent[current]
            local edge_idx = parent_edge_idx[current]
            local edge = graph.edges[prev][edge_idx]
            local reverse_edge = graph.edges[current][edge.reverse_idx]

            edge.flow = edge.flow + flow
            reverse_edge.flow = reverse_edge.flow - flow
            total_cost = total_cost + flow * edge.cost
            current = prev
        end

        total_flow = total_flow + flow
    end

    return total_cost, total_flow
end

-- Main solver function
function solve_job_assignment(candidate_array, job_requirements)
    local num_tiles = #candidate_array
    local num_villages = #VILLAGES

    -- Calculate total required jobs
    local total_required_jobs = 0
    for _, count in pairs(job_requirements) do
        total_required_jobs = total_required_jobs + count
    end

    -- Validate: can't require more jobs than available tiles
    if total_required_jobs > num_tiles then
        error("Total required jobs (" .. total_required_jobs .. ") exceeds number of available tiles (" .. num_tiles .. ")")
    end

    print("Available tiles: " .. num_tiles .. ", Required assignments: " .. total_required_jobs)

    -- Create network: source(1) -> villages(2..18) -> tiles(19..n+18) -> sink(n+19)
    local source = 1
    local village_start = 2
    local tile_start = village_start + num_villages
    local sink = tile_start + num_tiles
    local total_nodes = sink

    local graph = create_graph(total_nodes)

    -- Add edges from source to villages (capacity = required jobs for each village)
    for i, village in ipairs(VILLAGES) do
        local village_node = village_start + i - 1
        local required_jobs = job_requirements[village] or 0
        if required_jobs > 0 then
            add_edge(graph, source, village_node, required_jobs, 0)
        end
    end

    -- Add edges from villages to tiles (capacity = 1, cost = tile cost for village)
    for tile_idx, tile in ipairs(candidate_array) do
        local tile_node = tile_start + tile_idx - 1

        for i, village in ipairs(VILLAGES) do
            local village_node = village_start + i - 1
            local cost = tile[village] or math.huge

            if cost < math.huge then
                add_edge(graph, village_node, tile_node, 1, cost)
            end
        end

        -- Add edge from tile to sink (capacity = 1, cost = 0)
        add_edge(graph, tile_node, sink, 1, 0)
    end

    -- Solve using minimum cost flow (only need to assign required jobs, not all tiles)
    local min_cost, flow = min_cost_max_flow(graph, source, sink, total_required_jobs)

    if flow < total_required_jobs then
        error("No feasible solution found. Required flow: " .. total_required_jobs .. ", achieved flow: " .. flow)
    end

    -- Extract solution
    local assignments = {}
    for tile_idx = 1, num_tiles do
        local tile_node = tile_start + tile_idx - 1

        for i, village in ipairs(VILLAGES) do
            local village_node = village_start + i - 1

            -- Find the edge from village to tile
            for _, edge in ipairs(graph.edges[village_node]) do
                if edge.to == tile_node and edge.flow > 0 then
                    assignments[tile_idx] = village
                    break
                end
            end

            if assignments[tile_idx] then break end
        end
    end

    return {
        total_cost = min_cost,
        assignments = assignments,
        feasible = (flow == total_required_jobs),
        assigned_tiles = total_required_jobs,
        total_available_tiles = num_tiles
    }
end

-- Helper function to create a sample problem with excess tiles
function create_sample_problem()
    -- Sample tiles with costs for each village type (5 tiles available)
    local tiles = {
        {adobe = 0.1, tent = 0.3, orcish = 0.5, elven = 0.2, cottage = 0.4, human = 0.1, windmill = 0.6, stone = 0.3, tropical = 0.7, drake = 0.8, cave = 0.2, dwarven = 0.1, hut = 0.3, cabin = 0.5, igloo = 0.9, swamp = 0.6, merfolk = 0.8},
        {adobe = 0.2, tent = 0.1, orcish = 0.4, elven = 0.3, cottage = 0.2, human = 0.5, windmill = 0.1, stone = 0.4, tropical = 0.2, drake = 0.6, cave = 0.3, dwarven = 0.2, hut = 0.1, cabin = 0.4, igloo = 0.7, swamp = 0.3, merfolk = 0.5},
        {adobe = 0.3, tent = 0.2, orcish = 0.1, elven = 0.4, cottage = 0.3, human = 0.2, windmill = 0.5, stone = 0.1, tropical = 0.3, drake = 0.4, cave = 0.1, dwarven = 0.3, hut = 0.2, cabin = 0.1, igloo = 0.5, swamp = 0.2, merfolk = 0.4},
        {adobe = 0.05, tent = 0.4, orcish = 0.2, elven = 0.1, cottage = 0.6, human = 0.3, windmill = 0.2, stone = 0.05, tropical = 0.4, drake = 0.3, cave = 0.4, dwarven = 0.05, hut = 0.4, cabin = 0.3, igloo = 0.6, swamp = 0.4, merfolk = 0.3},
        {adobe = 0.4, tent = 0.25, orcish = 0.3, elven = 0.5, cottage = 0.1, human = 0.4, windmill = 0.3, stone = 0.2, tropical = 0.1, drake = 0.2, cave = 0.5, dwarven = 0.4, hut = 0.25, cabin = 0.2, igloo = 0.3, swamp = 0.1, merfolk = 0.2}
    }

    -- Job requirements for each village (only need to assign 3 jobs out of 5 available tiles)
    local requirements = {
        adobe = 2,
        tent = 1,
        stone = 1
        -- Total: 3 jobs to assign out of 5 available tiles
    }

    return tiles, requirements
end

-- Example usage
function example_usage()
    local tiles, requirements = create_sample_problem()

    print("Solving job assignment problem...")
    print("Number of tiles:", #tiles)

    local total_jobs = 0
    print("\nJob requirements:")
    for village, count in pairs(requirements) do
        print("  " .. village .. ": " .. count .. " jobs")
        total_jobs = total_jobs + count
    end
    print("Total jobs required:", total_jobs)

    local result = solve_job_assignment(tiles, requirements)

    print("\n=== SOLUTION ===")
    print("Total cost:", result.total_cost)
    print("Feasible:", result.feasible)

    if result.feasible then
        print("\nAssignments:")
        for tile_idx, village in ipairs(result.assignments) do
            if village then -- Only show assigned tiles
                local cost = tiles[tile_idx][village]
                print("  Tile " .. tile_idx .. " -> " .. village .. " (cost: " .. cost .. ")")
            end
        end

        print("\nUnassigned tiles:")
        for tile_idx = 1, #tiles do
            if not result.assignments[tile_idx] then
                print("  Tile " .. tile_idx .. " (unassigned)")
            end
        end

        print("\nSummary:")
        print("  Assigned: " .. result.assigned_tiles .. " tiles")
        print("  Unassigned: " .. (result.total_available_tiles - result.assigned_tiles) .. " tiles")
    end
end

-- Run example
example_usage()

return {
    solve_job_assignment = solve_job_assignment,
    create_sample_problem = create_sample_problem,
    VILLAGES = VILLAGES
}