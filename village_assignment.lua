-- Priority Queue Implementation WITHOUT cached size
local function create_pq_without_size()
    local heap = {}

    -- Internal helper: swap elements
    local function swap(i, j)
        heap[i], heap[j] = heap[j], heap[i]
    end

    -- Insert a tile with cost
    local function insert(tile, cost)
        local i = #heap + 1
		heap[i] = {tile = tile, cost = cost}
        while i > 1 do
            local parent = i >> 1
            if heap[parent].cost <= heap[i].cost then break end
            swap(i, parent)
            i = parent
        end
    end

    -- Pop the lowest-cost tile
    local function pop()
        if #heap == 0 then return nil end
        local top = heap[1]
        heap[1] = heap[#heap]
        heap[#heap] = nil

        local i = 1
        while true do
            local left = i << 1
            local right = left + 1
            local smallest = i

            if left <= #heap and heap[left].cost < heap[smallest].cost then
                smallest = left
            end
            if right <= #heap and heap[right].cost < heap[smallest].cost then
                smallest = right
            end

            if smallest == i then break end
            swap(i, smallest)
            i = smallest
        end

        return top.tile, top.cost
    end

    -- Check if the queue is empty
    local function is_empty()
        return #heap == 0
    end

    return {
        insert = insert,
        pop = pop,
        is_empty = is_empty,
        get_size = function() return #heap end
    }
end

-- Priority Queue Implementation WITH cached size (optimized)
local function create_pq_with_size()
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

    -- Check if the queue is empty
    local function is_empty()
        return size == 0
    end

    return {
        insert = insert,
        pop = pop,
        is_empty = is_empty,
		get_size = function() return size end
    }
end

-- Test Data Generation
local function generate_test_data(count)
    local data = {}
    math.randomseed(12345) -- Fixed seed for reproducible results
    for i = 1, count do
        data[i] = {
            tile = "tile_" .. i,
            cost = math.random(1, 1000)
        }
    end
    return data
end

-- Correctness Test
local function test_correctness(pq_func, name)
    print("\n=== Correctness Test: " .. name .. " ===")

    local pq = pq_func()
    local test_data = {
        {tile = "A", cost = 50},
        {tile = "B", cost = 30},
        {tile = "C", cost = 70},
        {tile = "D", cost = 10},
        {tile = "E", cost = 40}
    }

    -- Insert all items
    for _, item in ipairs(test_data) do
        pq.insert(item.tile, item.cost)
    end

    print("Initial size: " .. pq.get_size())
    print("Is empty: " .. tostring(pq.is_empty()))

    -- Pop all items (should come out in cost order: 10, 30, 40, 50, 70)
    local results = {}
    while not pq.is_empty() do
        local tile, cost = pq.pop()
        table.insert(results, {tile = tile, cost = cost})
    end

    print("Final size: " .. pq.get_size())
    print("Is empty: " .. tostring(pq.is_empty()))

    -- Verify order
    print("Popped in order:")
    local correct = true
    for i, result in ipairs(results) do
        print(string.format("  %d: %s (cost: %d)", i, result.tile, result.cost))
        if i > 1 and result.cost < results[i-1].cost then
            correct = false
            print("    ERROR: Out of order!")
        end
    end

    if correct then
        print("✓ Correctness test PASSED")
    else
        print("✗ Correctness test FAILED")
    end

    return correct
end

-- Performance Test with multiple runs for accuracy
local function test_performance(pq_func, name, test_sizes)
    print("\n=== Performance Test: " .. name .. " ===")

    for _, size in ipairs(test_sizes) do
        local num_runs = math.max(3, math.min(10, 1000 // size)) -- More runs for smaller sizes
        local insert_times = {}
        local mixed_times = {}

        -- Run multiple times and average
        for run = 1, num_runs do
            local test_data = generate_test_data(size + run) -- Vary data slightly

            -- Test insertions
            local pq = pq_func()
            collectgarbage("collect") -- Clean state

            local start_time = os.clock()
            for _, item in ipairs(test_data) do
                pq.insert(item.tile, item.cost)
            end
            local insert_time = os.clock() - start_time
            table.insert(insert_times, insert_time)

            -- Test mixed operations
            start_time = os.clock()
            local operations = 0

            -- Pop half the items
            for i = 1, size // 2 do
                pq.pop()
                operations = operations + 1
            end

            -- Insert some more
            for i = 1, size // 4 do
                pq.insert("extra_" .. i, math.random(1, 1000))
                operations = operations + 1
            end

            -- Pop remaining items
            while not pq.is_empty() do
                pq.pop()
                operations = operations + 1
            end

            local mixed_time = os.clock() - start_time
            table.insert(mixed_times, mixed_time / operations) -- Per-operation time
        end

        -- Calculate statistics
        table.sort(insert_times)
        table.sort(mixed_times)

        local insert_median = insert_times[math.ceil(#insert_times / 2)]
        local mixed_median = mixed_times[math.ceil(#mixed_times / 2)]
        local insert_avg = 0
        local mixed_avg = 0

        for i = 1, #insert_times do
            insert_avg = insert_avg + insert_times[i]
            mixed_avg = mixed_avg + mixed_times[i]
        end
        insert_avg = insert_avg / #insert_times
        mixed_avg = mixed_avg / #mixed_times

        print(string.format("Size %d (%d runs):", size, num_runs))
        print(string.format("  Insert - Avg: %.2f µs/op, Median: %.2f µs/op",
                          insert_avg * 1000000 / size, insert_median * 1000000 / size))
        print(string.format("  Mixed  - Avg: %.2f µs/op, Median: %.2f µs/op",
                          mixed_avg * 1000000, mixed_median * 1000000))
        print(string.format("  Range: Insert [%.2f-%.2f], Mixed [%.2f-%.2f] µs/op",
                          insert_times[1] * 1000000 / size, insert_times[#insert_times] * 1000000 / size,
                          mixed_times[1] * 1000000, mixed_times[#mixed_times] * 1000000))
    end
end

-- Memory usage approximation test
local function test_memory_usage(pq_func, name, test_size)
    print("\n=== Memory Usage Test: " .. name .. " ===")

    -- Force garbage collection before test
    collectgarbage("collect")
    local mem_before = collectgarbage("count")

    local pqs = {}
    for i = 1, 10 do  -- Create multiple instances
        local pq = pq_func()
        for j = 1, test_size do
            pq.insert("item_" .. j, j)
        end
        pqs[i] = pq
    end

    collectgarbage("collect")
    local mem_after = collectgarbage("count")

    local mem_used = mem_after - mem_before
    print(string.format("Memory used: %.2f KB (%.2f KB per instance)",
                      mem_used, mem_used / 10))

    return mem_used
end

-- Stress Test
local function stress_test(pq_func, name)
    print("\n=== Stress Test: " .. name .. " ===")

    local pq = pq_func()
    local operations = 0
    local start_time = os.clock()

    -- Random operations for 2 seconds
    math.randomseed(os.time())
    while os.clock() - start_time < 2.0 do
        local op = math.random(1, 3)
        if op == 1 or pq.get_size() < 10 then
            -- Insert
            pq.insert("stress_item", math.random(1, 10000))
        elseif op == 2 then
            -- Pop
            pq.pop()
        else
            -- Check empty
            pq.is_empty()
        end
        operations = operations + 1
    end

    local total_time = os.clock() - start_time
    print(string.format("Operations: %d", operations))
    print(string.format("Time: %.4f seconds", total_time))
    print(string.format("Ops/sec: %.0f", operations / total_time))
    print(string.format("Final size: %d", pq.get_size()))
end

-- Main test runner
local function run_all_tests()
    print("Priority Queue Comparison Test Suite")
    print("====================================")

    local test_sizes = {100, 1000, 5000}

    -- Correctness tests
    local correct1 = test_correctness(create_pq_without_size, "WITHOUT cached size")
    local correct2 = test_correctness(create_pq_with_size, "WITH cached size")

    if not (correct1 and correct2) then
        print("\n❌ CORRECTNESS TESTS FAILED - stopping here")
        return
    end

    print("\n✅ Both implementations are CORRECT")

    -- Performance tests
    test_performance(create_pq_without_size, "WITHOUT cached size", test_sizes)
    test_performance(create_pq_with_size, "WITH cached size", test_sizes)

    -- Memory tests
    local mem1 = test_memory_usage(create_pq_without_size, "WITHOUT cached size", 100)
    local mem2 = test_memory_usage(create_pq_with_size, "WITH cached size", 100)

    -- Stress tests
    stress_test(create_pq_without_size, "WITHOUT cached size")
    stress_test(create_pq_with_size, "WITH cached size")

    -- Summary
    print("\n" .. string.rep("=", 50))
    print("SUMMARY")
    print(string.rep("=", 50))
    print("✅ Both implementations produce correct results")

    local mem_diff = ((mem2 - mem1) / mem1) * 100
    if math.abs(mem_diff) < 5 then
        print("📊 Memory usage: Similar (~" .. string.format("%.1f", mem_diff) .. "% difference)")
    elseif mem2 > mem1 then
        print("📊 WITH cached size uses ~" .. string.format("%.1f", mem_diff) .. "% more memory")
    else
        print("📊 WITH cached size uses ~" .. string.format("%.1f", -mem_diff) .. "% less memory")
    end

    print("🚀 Performance: Run the tests above to see detailed timing comparisons")
    print("\nRecommendation: Use the 'WITH cached size' version for better performance")
    print("in most scenarios, especially with frequent size checks or large datasets.")
end

-- Run the tests
run_all_tests()